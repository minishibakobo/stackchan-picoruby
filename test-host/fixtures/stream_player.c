#include <stdio.h>
#include <stdlib.h>

#include "multicore_task.h"
#include "../../mrbgems/picoruby-stackchan_logic/include/stackchan_desk.h"
#include "../../mrbgems/picoruby-stackchan-sound/include/stackchan_stream.h"
#include "../../mrbgems/picoruby-stackchan-sound/engine/stackchan_voice_port.h"

static uint8_t input[1 << 20];
static int size, sent, chunk, every, finish, stop_at, cut_at, blocks, finishes;
static void (*job)(void);

static bool locked;
void MULTICORE_lock(multicore_lock_t *lock) { (void)lock; if (locked) exit(9); locked = true; }
void MULTICORE_unlock(multicore_lock_t *lock) { (void)lock; if (!locked) exit(9); locked = false; }
void stackchan_ear_port_duck(int on) { (void)on; }
void stackchan_ear_port_cut(void) {}

bool
stackchan_voice_port_run(void (*run)(void))
{
  job = run;
  return true;
}

void stackchan_voice_port_finish(void) { finishes++; }
int stackchan_voice_port_level(void) { return 0; }
bool stackchan_voice_port_was_cut(void) { return cut_at && blocks >= cut_at; }

bool
stackchan_voice_port_write(const int16_t *samples, int count, int rate)
{
  if (locked) exit(8);
  if (rate != 8000) exit(5);
  if (stackchan_voice_port_was_cut()) return false;
  fwrite(samples, 2, count, stdout);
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
  cut_at = atoi(argv[5]);
  size = (int)fread(input, 1, sizeof input, stdin);
  if (!stackchan_stream_open() || stackchan_stream_open()) return 2;
  job();
  if (stackchan_stream_push(input, 1) != -1 || stackchan_stream_stop()) return 3;
  fprintf(stderr, "%s,finishes:%d\n", stackchan_stream_report(), finishes);
  return 0;
}
