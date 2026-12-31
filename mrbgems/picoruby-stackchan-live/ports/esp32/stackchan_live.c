#include <string.h>

#include "esp_heap_caps.h"
#include "esp_random.h"
#include "host/ble_gap.h"
#include "host/ble_hs.h"
#include "host/ble_l2cap.h"
#include "host/ble_sm.h"
#include "nimble/nimble_port.h"
#include "os/os_mbuf.h"
#include "os/os_mempool.h"

#include "../src/ble_hs_priv.h"

#include "../mrbgems/picoruby-ble/ports/esp32/ble_common.h"

#include "../../include/live_door.h"
#include "../../include/stackchan_live.h"
#include "../../include/stackchan_live_port.h"

#define BLOCKS         4
#define BLOCK_BYTES    (sizeof(struct os_mbuf) + sizeof(struct os_mbuf_pkthdr) + STACKCHAN_LIVE_SDU_BYTES)
#define FEWEST_BUFFERS 5
#define SMALLEST_PIECE 97
#define ALL_BUFFERS    (CONFIG_BT_NIMBLE_MSYS_1_BLOCK_COUNT + CONFIG_BT_NIMBLE_MSYS_2_BLOCK_COUNT)
_Static_assert(STACKCHAN_LIVE_PACKETS_AHEAD + FEWEST_BUFFERS <= CONFIG_BT_NIMBLE_MSYS_1_BLOCK_COUNT, "a packet is never cut for want of buffers");

#define DATA_BYTES     STACKCHAN_LIVE_ACL_BYTES
#define DATA_US        2120

#define GET(shared)        __atomic_load_n(&(shared), __ATOMIC_ACQUIRE)
#define SET(shared, value) __atomic_store_n(&(shared), (value), __ATOMIC_RELEASE)

static struct os_mempool memory;
static struct os_mbuf_pool pool;
static os_membuf_t *blocks;
static struct ble_npl_event send_asked, close_asked, hear_asked, pair_asked, door_changed;
static void (*wake)(void);

static struct ble_l2cap_chan *channel;
static int links;

static int link_now, part_link;
static uint16_t viewer;
static bool sending;
static struct os_mbuf *part;

static uint8_t heard[STACKCHAN_LIVE_HEARD_BYTES];
static int heard_link;
static size_t heard_bytes;

static uint16_t stranger;

static void
forget_channel(void)
{
  channel = NULL;
  SET(link_now, 0);
  SET(sending, false);
}

static void
hang_up(void)
{
  struct ble_l2cap_chan *chan = channel;
  if (!chan) return;
  forget_channel();
  ble_l2cap_disconnect(chan);
}

static void
on_close_asked(struct ble_npl_event *event)
{
  (void)event;
  hang_up();
}

static void
on_send_asked(struct ble_npl_event *event)
{
  struct os_mbuf *given = part;
  (void)event;
  if (!channel || part_link != link_now) {
    os_mbuf_free_chain(given);
    SET(sending, false);
    return;
  }
  const int result = ble_l2cap_send(channel, given);
  if (result == BLE_HS_ESTALLED) return;
  if (result == BLE_HS_EBUSY || result == BLE_HS_EBADDATA) os_mbuf_free_chain(given);
  if (result != 0) hang_up();
  SET(sending, false);
  wake();
}

static int
get_ready_to_hear(struct ble_l2cap_chan *chan)
{
  struct os_mbuf *next = os_mbuf_get_pkthdr(&pool, 0);
  if (!next) return BLE_HS_ENOMEM;
  const int result = ble_l2cap_recv_ready(chan, next);
  if (result == BLE_HS_EBUSY) os_mbuf_free_chain(next);
  return result;
}

static void
on_hear_asked(struct ble_npl_event *event)
{
  (void)event;
  if (channel && heard_link == link_now && get_ready_to_hear(channel) != 0) hang_up();
}

static void
hear(struct os_mbuf *packet)
{
  const size_t count = packet ? OS_MBUF_PKTLEN(packet) : 0;
  const bool fits = count > 0 && count <= sizeof heard && GET(heard_bytes) == 0;
  if (fits) {
    os_mbuf_copydata(packet, 0, (int)count, heard);
    heard_link = link_now;
    SET(heard_bytes, count);
  }
  os_mbuf_free_chain(packet);
  if (!fits) hang_up();
}

static int
show_number(uint16_t conn, const struct ble_gap_passkey_params *asked)
{
  struct ble_sm_io answer = {.action = BLE_SM_IOACT_DISP, .passkey = live_door_ask(esp_random())};
  if (asked->action == BLE_SM_IOACT_DISP) ble_sm_inject_io(conn, &answer);
  return 0;
}

static int
on_gap_event(struct ble_gap_event *event, void *generation)
{
  if (event->type == BLE_GAP_EVENT_PASSKEY_ACTION) return show_number(event->passkey.conn_handle, &event->passkey.params);
  if (event->type == BLE_GAP_EVENT_ENC_CHANGE || event->type == BLE_GAP_EVENT_DISCONNECT) live_door_answered();
  return picoruby_ble_gap_event(event, generation);
}

static void
on_pair_asked(struct ble_npl_event *event)
{
  (void)event;
  if (ble_gap_set_event_cb(stranger, on_gap_event, picoruby_ble_gap_arg()) == 0) ble_gap_security_initiate(stranger);
}

static void
on_door_changed(struct ble_npl_event *event)
{
  static struct ble_hs_cfg before;
  static bool changed;
  (void)event;
  if (live_door_is_open() == changed) return;
  if (!changed) before = ble_hs_cfg;
  changed = !changed;
  ble_hs_cfg.sm_io_cap = changed ? BLE_HS_IO_DISPLAY_ONLY : before.sm_io_cap;
  ble_hs_cfg.sm_mitm = changed ? 1 : before.sm_mitm;
  ble_hs_cfg.sm_sc = changed ? 1 : before.sm_sc;
  ble_hs_cfg.sm_sc_only = changed ? 1 : before.sm_sc_only;
}

static int
admit(uint16_t conn, struct ble_l2cap_chan *chan)
{
  struct ble_gap_conn_desc desc;
  if (channel) return BLE_HS_ENOMEM;
  if (ble_gap_conn_find(conn, &desc) != 0) return BLE_HS_ENOTCONN;
  const struct ble_gap_sec_state *state = &desc.sec_state;
  const live_door_t answer = live_door_knock(state->encrypted, state->authenticated, (int)state->key_size);
  if (answer == LIVE_DOOR_IN) return get_ready_to_hear(chan);
  if (answer == LIVE_DOOR_ASK) {
    stranger = conn;
    ble_npl_eventq_put(nimble_port_get_dflt_eventq(), &pair_asked);
    return BLE_HS_EAUTHEN;
  }
  return BLE_HS_EAUTHOR;
}

static void
connected(struct ble_l2cap_chan *chan, uint16_t conn)
{
  struct ble_l2cap_chan_info info;
  if (ble_l2cap_get_chan_info(chan, &info) != 0) return;
  if (info.peer_coc_mtu < STACKCHAN_LIVE_SDU_BYTES || chan->peer_coc_mps < SMALLEST_PIECE) {
    ble_l2cap_disconnect(chan);
    return;
  }
  ble_gap_set_data_len(conn, DATA_BYTES, DATA_US);
  ble_gap_set_prefered_le_phy(conn, BLE_GAP_LE_PHY_2M_MASK, BLE_GAP_LE_PHY_2M_MASK, BLE_GAP_LE_PHY_CODED_ANY);
  channel = chan;
  SET(viewer, conn);
  links = links % INT16_MAX + 1;
  SET(link_now, links);
}

static int
on_event(struct ble_l2cap_event *event, void *context)
{
  (void)context;
  switch (event->type) {
  case BLE_L2CAP_EVENT_COC_ACCEPT:
    return admit(event->accept.conn_handle, event->accept.chan);
  case BLE_L2CAP_EVENT_COC_CONNECTED:
    if (event->connect.status == 0) connected(event->connect.chan, event->connect.conn_handle);
    break;
  case BLE_L2CAP_EVENT_COC_DISCONNECTED:
    if (event->disconnect.chan == channel) forget_channel();
    break;
  case BLE_L2CAP_EVENT_COC_DATA_RECEIVED:
    hear(event->receive.sdu_rx);
    break;
  case BLE_L2CAP_EVENT_COC_TX_UNSTALLED:
    if (event->tx_unstalled.chan != channel) break;
    if (event->tx_unstalled.status != 0) hang_up();
    SET(sending, false);
    break;
  }
  wake();
  return 0;
}

static bool
make_pool(void)
{
  if (blocks) return true;
  os_membuf_t *made = heap_caps_calloc(OS_MEMPOOL_SIZE(BLOCKS, BLOCK_BYTES), sizeof *made, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT);
  if (!made) return false;
  if (os_mempool_init(&memory, BLOCKS, BLOCK_BYTES, made, "live") != 0 || os_mbuf_pool_init(&pool, &memory, BLOCK_BYTES, BLOCKS) != 0) {
    heap_caps_free(made);
    return false;
  }
  ble_npl_event_init(&send_asked, on_send_asked, NULL);
  ble_npl_event_init(&close_asked, on_close_asked, NULL);
  ble_npl_event_init(&hear_asked, on_hear_asked, NULL);
  ble_npl_event_init(&pair_asked, on_pair_asked, NULL);
  ble_npl_event_init(&door_changed, on_door_changed, NULL);
  blocks = made;
  return true;
}

bool
stackchan_live_port_open(int psm, void (*on_change)(void))
{
  wake = on_change;
  if (!make_pool()) return false;
  const int made = ble_l2cap_create_server((uint16_t)psm, STACKCHAN_LIVE_HEARD_BYTES, on_event, NULL);
  return made == 0 || made == BLE_HS_EALREADY;
}

void
stackchan_live_port_watch_door(void)
{
  ble_npl_eventq_put(nimble_port_get_dflt_eventq(), &door_changed);
}

void
stackchan_live_port_close(void)
{
  ble_npl_eventq_put(nimble_port_get_dflt_eventq(), &close_asked);
}

int
stackchan_live_port_link(void)
{
  return GET(link_now);
}

static int
packets_ahead(void)
{
  int packets = ALL_BUFFERS - os_msys_num_free();
  ble_hs_lock();
  const struct ble_hs_conn *conn = ble_hs_conn_find(GET(viewer));
  if (conn) packets += conn->bhc_outstanding_pkts;
  ble_hs_unlock();
  return packets;
}

bool
stackchan_live_port_ready(void)
{
  return GET(link_now) != 0 && !GET(sending) && packets_ahead() <= STACKCHAN_LIVE_PACKETS_AHEAD;
}

bool
stackchan_live_port_send(int link, const uint8_t *head, size_t head_count, const uint8_t *bytes, size_t count)
{
  struct os_mbuf *given = os_mbuf_get_pkthdr(&pool, 0);
  if (!given) return false;
  if (os_mbuf_append(given, head, (uint16_t)head_count) != 0 || os_mbuf_append(given, bytes, (uint16_t)count) != 0) {
    os_mbuf_free_chain(given);
    return false;
  }
  part = given;
  part_link = link;
  SET(sending, true);
  ble_npl_eventq_put(nimble_port_get_dflt_eventq(), &send_asked);
  return true;
}

size_t
stackchan_live_port_hear(int link, uint8_t *to)
{
  const size_t count = GET(heard_bytes);
  if (count == 0) return 0;
  const bool current = heard_link == link;
  if (current) memcpy(to, heard, count);
  SET(heard_bytes, 0);
  ble_npl_eventq_put(nimble_port_get_dflt_eventq(), &hear_asked);
  return current ? count : 0;
}

void *
stackchan_live_port_alloc(size_t bytes)
{
  return heap_caps_calloc(1, bytes, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT);
}
