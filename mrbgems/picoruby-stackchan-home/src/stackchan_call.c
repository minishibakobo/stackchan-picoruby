#include "../../picoruby-stackchan-sound/engine/overlay/src/stackchan_voice_port.h"
#include "../../picoruby-stackchan-sound/include/stackchan_ear.h"
#include "../../picoruby-stackchan-sound/include/stackchan_ear_port.h"
#include "../include/stackchan_call.h"
#include "../include/stackchan_call_port.h"

#define PIECE        320
#define AUDIBLE_PEAK 256
#define WAIT_MS      10
#define ECHO_US      550000
#define GIVE_UP_US   20000000

static bool on, hung_up, hears;

static void
set(bool *flag, bool value)
{
  __atomic_store_n(flag, value, __ATOMIC_RELEASE);
}

static bool
is(const bool *flag)
{
  return __atomic_load_n(flag, __ATOMIC_ACQUIRE);
}

static void
hear(const int16_t *samples, size_t count)
{
  if (is(&hears)) stackchan_call_port_send(samples, count);
}

static bool
audible(const int16_t *samples, size_t count)
{
  for (size_t i = 0; i < count; i++) {
    if (samples[i] >= AUDIBLE_PEAK || samples[i] <= -AUDIBLE_PEAK) return true;
  }
  return false;
}

static void
fall_silent(void)
{
  stackchan_ear_port_cut();
  stackchan_voice_port_finish();
}

static bool
play(bool *loud)
{
  int16_t samples[PIECE];
  bool flushed = false;
  const size_t count = stackchan_call_port_read(samples, PIECE, &flushed);
  if (flushed) fall_silent();
  if (!count) return false;
  *loud = audible(samples, count);
  if (*loud) set(&hears, false);
  stackchan_voice_port_write(samples, (int)count, STACKCHAN_CALL_RATE);
  return true;
}

static bool
talk(void)
{
  bool live = false;
  int64_t quiet_at = 0;
  while (!is(&hung_up)) {
    stackchan_call_event_t event;
    while ((event = stackchan_call_port_event()) != STACKCHAN_CALL_NOTHING) {
      if (event == STACKCHAN_CALL_ENDED) return true;
      live = true;
    }
    bool loud = false;
    const bool played = play(&loud);
    const int64_t now = stackchan_ear_port_now_us();
    if (loud) quiet_at = now + ECHO_US;
    set(&hears, live && now >= quiet_at);
    if (!played) stackchan_ear_port_sleep_ms(WAIT_MS);
  }
  return false;
}

static void
wait_for_the_end(void)
{
  const int64_t give_up = stackchan_ear_port_now_us() + GIVE_UP_US;
  stackchan_call_port_end();
  while (stackchan_call_port_event() != STACKCHAN_CALL_ENDED && stackchan_ear_port_now_us() < give_up) {
    stackchan_ear_port_sleep_ms(WAIT_MS);
  }
}

static void
call(void)
{
  stackchan_call_port_begin();
  const bool muse_ended_it = talk();
  set(&hears, false);
  stackchan_ear_send_to(NULL);
  if (muse_ended_it) {
    bool loud;
    while (!is(&hung_up) && play(&loud)) continue;
    stackchan_voice_port_finish();
  }
  else {
    fall_silent();
    wait_for_the_end();
  }
  set(&on, false);
}

bool
stackchan_call_start(void)
{
  if (is(&on) || !stackchan_call_port_ready()) return false;
  set(&hung_up, false);
  set(&on, true);
  stackchan_ear_send_to(hear);
  if (stackchan_voice_port_run(call)) return true;
  stackchan_ear_send_to(NULL);
  set(&on, false);
  return false;
}

void
stackchan_call_hang_up(void)
{
  set(&hears, false);
  set(&hung_up, true);
}

bool
stackchan_call_is_on(void)
{
  return is(&on);
}

#if defined(PICORB_VM_MRUBY)
#include "mruby/stackchan_call.c"
#endif
