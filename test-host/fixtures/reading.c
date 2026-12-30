#include <stdio.h>

#include "../../mrbgems/picoruby-stackchan-sound/engine/overlay/src/stackchan_reading.h"

int
main(int argc, char **argv)
{
  char text[4096], reading[STACKCHAN_READING_BYTES];
  (void)argv;
  text[fread(text, 1, sizeof text - 1, stdin)] = 0;
  if (!stackchan_reading_of(text, reading, argc > 1)) return 3;
  fputs(reading, stdout);
  return 0;
}
