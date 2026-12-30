#ifndef STACKCHAN_TABLE_H
#define STACKCHAN_TABLE_H
#include <stdint.h>

#include "speak.h"
#include "stackchan_reading.h"

#define STACKCHAN_TABLE_WORDS (HYO_SPEAK_WORDS + STACKCHAN_READING_BYTES / 4)

#ifdef __cplusplus
extern "C" {
#endif
int stackchan_table_open(uint32_t *work);
int stackchan_table_say(uint32_t *work, const char *kana);
#ifdef __cplusplus
}
#endif
#endif
