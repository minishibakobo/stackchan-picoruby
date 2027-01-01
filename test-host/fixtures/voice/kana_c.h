#ifndef KANA_C_H
#define KANA_C_H
#include <stddef.h>
#include <stdint.h>
#include <string.h>
enum { KANA_SPOKEN = 1, KANA_GUESS_UNKNOWN = 2, KANA_KEEP_ASCII = 8, KANA_NUMBERS = 16, KANA_OK = 0, KANA_EDICT = -2 };
typedef struct { int opened; } kana_reader_t;
typedef struct { int used; } kana_workspace_t;
extern int dictionary_result, kana_result;
static inline int
kana_open(kana_reader_t *reader, const void *data, size_t bytes)
{
  reader->opened = data && bytes == 4;
  return dictionary_result;
}
static inline int
kana_convert(kana_reader_t *reader, kana_workspace_t *work, const char *text, char *out, size_t room, unsigned flags)
{
  work->used = reader->opened;
  if (kana_result < 0 || flags != (KANA_SPOKEN | KANA_KEEP_ASCII | KANA_NUMBERS | KANA_GUESS_UNKNOWN) || strlen(text) >= room) return -5;
  strcpy(out, text);
  return KANA_OK;
}
static inline size_t
kana_chunk(const char *kana, size_t most)
{
  size_t bytes = 0;
  while (kana[bytes]) {
    size_t next = bytes + 1;
    while ((kana[next] & 0xC0) == 0x80) next++;
    if (next > most) break;
    bytes = next;
  }
  return bytes;
}
#endif
