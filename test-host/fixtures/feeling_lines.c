#include "../../mrbgems/picoruby-stackchan-feeling/src/stackchan_feeling.c"

#include <stdio.h>

int
main(void)
{
  char line[4096];
  while (fgets(line, sizeof(line), stdin)) {
    const char *name = stackchan_feeling_choose(line, strcspn(line, "\n"));
    puts(name ? name : "-");
  }
}
