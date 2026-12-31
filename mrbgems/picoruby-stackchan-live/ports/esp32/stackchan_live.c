#include "esp_heap_caps.h"
#include "host/ble_gap.h"
#include "host/ble_hs.h"
#include "host/ble_l2cap.h"
#include "nimble/nimble_port.h"
#include "os/os_mbuf.h"
#include "os/os_mempool.h"

#include "../../include/stackchan_live.h"
#include "../../include/stackchan_live_port.h"

#define SENT_BYTES     (1 + STACKCHAN_LIVE_PART_BYTES)
#define HEARD_BYTES    64
#define BLOCKS         4
#define BLOCK_BYTES    (sizeof(struct os_mbuf) + sizeof(struct os_mbuf_pkthdr) + SENT_BYTES)
#define BUFFERS_IN_USE 12
#define ALL_BUFFERS    (CONFIG_BT_NIMBLE_MSYS_1_BLOCK_COUNT + CONFIG_BT_NIMBLE_MSYS_2_BLOCK_COUNT)
#define DATA_BYTES     251
#define DATA_US        2120

#define GET(shared)        __atomic_load_n(&(shared), __ATOMIC_ACQUIRE)
#define SET(shared, value) __atomic_store_n(&(shared), (value), __ATOMIC_RELEASE)

static struct os_mempool memory;
static struct os_mbuf_pool pool;
static os_membuf_t *blocks;
static struct ble_npl_event send_asked, close_asked;
static void (*wake)(void);

static struct ble_l2cap_chan *channel;
static int links;

static int link_now, room_now, part_link;
static bool sending;
static struct os_mbuf *part;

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
  struct os_mbuf *heard = os_mbuf_get_pkthdr(&pool, 0);
  return heard ? ble_l2cap_recv_ready(chan, heard) : BLE_HS_ENOMEM;
}

static void
connected(struct ble_l2cap_chan *chan, uint16_t conn)
{
  struct ble_l2cap_chan_info info;
  if (ble_l2cap_get_chan_info(chan, &info) != 0) return;
  ble_gap_set_data_len(conn, DATA_BYTES, DATA_US);
  ble_gap_set_prefered_le_phy(conn, BLE_GAP_LE_PHY_2M_MASK, BLE_GAP_LE_PHY_2M_MASK, BLE_GAP_LE_PHY_CODED_ANY);
  channel = chan;
  links = links % INT16_MAX + 1;
  SET(room_now, info.peer_coc_mtu > SENT_BYTES ? STACKCHAN_LIVE_PART_BYTES : info.peer_coc_mtu - 1);
  SET(link_now, links);
}

static int
on_event(struct ble_l2cap_event *event, void *context)
{
  int result = 0;
  (void)context;
  switch (event->type) {
  case BLE_L2CAP_EVENT_COC_ACCEPT:
    return channel ? BLE_HS_ENOMEM : get_ready_to_hear(event->accept.chan);
  case BLE_L2CAP_EVENT_COC_CONNECTED:
    if (event->connect.status == 0) connected(event->connect.chan, event->connect.conn_handle);
    break;
  case BLE_L2CAP_EVENT_COC_DISCONNECTED:
    if (event->disconnect.chan == channel) forget_channel();
    break;
  case BLE_L2CAP_EVENT_COC_DATA_RECEIVED:
    os_mbuf_free_chain(event->receive.sdu_rx);
    result = get_ready_to_hear(event->receive.chan);
    break;
  case BLE_L2CAP_EVENT_COC_TX_UNSTALLED:
    if (event->tx_unstalled.chan != channel) break;
    if (event->tx_unstalled.status != 0) hang_up();
    SET(sending, false);
    break;
  }
  wake();
  return result;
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
  blocks = made;
  return true;
}

bool
stackchan_live_port_open(int psm, void (*on_change)(void))
{
  wake = on_change;
  if (!make_pool()) return false;
  const int made = ble_l2cap_create_server((uint16_t)psm, HEARD_BYTES, on_event, NULL);
  return made == 0 || made == BLE_HS_EALREADY;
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

int
stackchan_live_port_room(void)
{
  if (GET(link_now) == 0 || GET(sending) || os_msys_num_free() < ALL_BUFFERS - BUFFERS_IN_USE) return 0;
  return GET(room_now);
}

bool
stackchan_live_port_send(int link, uint8_t kind, const uint8_t *bytes, size_t count)
{
  struct os_mbuf *given = os_mbuf_get_pkthdr(&pool, 0);
  if (!given) return false;
  if (os_mbuf_append(given, &kind, 1) != 0 || os_mbuf_append(given, bytes, (uint16_t)count) != 0) {
    os_mbuf_free_chain(given);
    return false;
  }
  part = given;
  part_link = link;
  SET(sending, true);
  ble_npl_eventq_put(nimble_port_get_dflt_eventq(), &send_asked);
  return true;
}

void *
stackchan_live_port_alloc(size_t bytes)
{
  return heap_caps_calloc(1, bytes, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT);
}
