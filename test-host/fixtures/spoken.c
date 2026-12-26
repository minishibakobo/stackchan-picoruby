#include <stdio.h>

#include "../../mrbgems/picoruby-stackchan-sound/engine/overlay/src/stackchan_spoken.h"

int
main(void)
{
  char text[1024];
  text[fread(text, 1, sizeof text - 1, stdin)] = 0;
  stackchan_spoken_only(text);
  fputs(text, stdout);
  return 0;
}
