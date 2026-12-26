#include <stdio.h>
#include <stdlib.h>

#include "../../mrbgems/picoruby-stackchan-sound/include/stackchan_stream.h"
#include "../../mrbgems/picoruby-stackchan-sound/engine/overlay/src/stackchan_voice_port.h"

static uint8_t input[1 << 20];
static int size, sent, chunk, every, finish, stop_at, blocks, level_most;
static void (*job)(void);

void *stackchan_voice_port_alloc(size_t bytes) { return calloc(1, bytes); }

bool
stackchan_voice_port_run(void (*run)(void))
{
  job = run;
  return true;
}

bool
stackchan_voice_port_write(const int16_t *samples, int count)
{
  fwrite(samples, 2, count, stdout);
  if (stackchan_sound_level() > level_most) level_most = stackchan_sound_level();
  if (++blocks == stop_at && !stackchan_stream_stop()) exit(4);
  if (blocks % every) return true;
  const int n = size - sent < chunk ? size - sent : chunk;
  if (n && stackchan_stream_push(input + sent, n) >= 0) sent += n;
  if (sent == size && finish) stackchan_stream_finish();
  return true;
}

int
main(int argc, char **argv)
{
  chunk = atoi(argv[1]);
  every = atoi(argv[2]);
  finish = atoi(argv[3]);
  stop_at = atoi(argv[4]);
  size = (int)fread(input, 1, sizeof input, stdin);
  if (!stackchan_stream_open() || stackchan_stream_open()) return 2;
  job();
  if (stackchan_stream_push(input, 1) != -1 || stackchan_stream_stop()) return 3;
  fprintf(stderr, "%s,level_most:%d,level_last:%d\n", stackchan_stream_report(), level_most, stackchan_sound_level());
  return 0;
}
