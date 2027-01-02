#include "../../mrbgems/picoruby-stackchan-feeling/src/stackchan_feeling.c"

#include <stdio.h>
#include <stdlib.h>

int
main(void)
{
  char line[4096];
  while (fgets(line, sizeof(line), stdin)) {
    const size_t length = strcspn(line, "\n");
    char *text = malloc(length);
    if (length) memcpy(text, line, length);
    const char *name = stackchan_feeling_choose(text, length);
    puts(name ? name : "-");
    free(text);
  }
}
