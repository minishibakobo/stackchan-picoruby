#include <stdio.h>

#include "spinel_mrbgem/stackchan_logic.h"
#include "stackchan_desk.h"

#include "../include/stackchan_stream.h"
#include "../engine/overlay/src/stackchan_voice_port.h"

#define BLOCK_SAMPLES 128
#define STREAM_RATE   8000
#define OVER          0

static bool playing;

static void
play(void)
{
  int16_t pcm[BLOCK_SAMPLES];
  intptr_t step = OVER;
  do {
    for (int i = 0; i < BLOCK_SAMPLES; i++) pcm[i] = 0;
    stackchan_desk_open(pcm);
    stackchan_desk_close(stackchan_logic_StackchanLogic_stream_step(&step));
  } while (step != OVER && stackchan_voice_port_write(pcm, BLOCK_SAMPLES, STREAM_RATE));
  const bool cut = stackchan_voice_port_was_cut();
  stackchan_voice_port_finish();
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_stream_close(cut));
  __atomic_store_n(&playing, false, __ATOMIC_RELEASE);
}

bool
stackchan_stream_open(void)
{
  bool opened = false;
  if (stackchan_stream_playing()) return false;
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_stream_open(&opened));
  if (!opened) return false;
  __atomic_store_n(&playing, true, __ATOMIC_RELEASE);
  if (stackchan_voice_port_run(play)) return true;
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_stream_close(false));
  __atomic_store_n(&playing, false, __ATOMIC_RELEASE);
  return false;
}

int
stackchan_stream_push(const uint8_t *adpcm, int bytes)
{
  intptr_t room = -1;
  stackchan_desk_open((void *)adpcm);
  stackchan_desk_close(stackchan_logic_StackchanLogic_stream_push(bytes, &room));
  return (int)room;
}

bool
stackchan_stream_finish(void)
{
  bool finished = false;
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_stream_finish(&finished));
  return finished;
}

bool
stackchan_stream_stop(void)
{
  bool stopped = false;
  stackchan_desk_open(NULL);
  stackchan_desk_close(stackchan_logic_StackchanLogic_stream_stop(&stopped));
  return stopped;
}

bool
stackchan_stream_playing(void)
{
  return __atomic_load_n(&playing, __ATOMIC_ACQUIRE);
}

const char *
stackchan_stream_report(void)
{
  static char line[80];
  const char *report = "";
  size_t length = 0;
  stackchan_desk_open(NULL);
  const int raised = stackchan_logic_StackchanLogic_stream_report(&report, &length);
  snprintf(line, sizeof line, "%.*s", (int)length, report);
  stackchan_desk_close(raised);
  return line;
}

#if defined(PICORB_VM_MRUBY)
#include "mruby/stackchan_stream.c"
#endif
