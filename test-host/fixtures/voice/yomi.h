#ifndef YOMI_H
#define YOMI_H
#include <stdint.h>
#include <string.h>
#define YOMI_WORDS 256
typedef struct { int opened; } yomi_dic;
extern int dictionary_result;
static inline int
yomi_open(yomi_dic *dictionary, const void *data, uint32_t size)
{
  dictionary->opened = data && size == 4;
  return dictionary_result;
}
static inline const char *
yomi_next(const yomi_dic *dictionary, void *work, const char **text)
{
  char *reading = work;
  while (dictionary->opened && **text) {
    const char *stop = strstr(*text, "。");
    const size_t bytes = stop ? (size_t)(stop - *text) + strlen("。") : strlen(*text);
    memcpy(reading, *text, bytes);
    reading[bytes] = 0;
    *text += bytes;
    if (!strstr(reading, "★")) return reading;
  }
  return NULL;
}
#endif
