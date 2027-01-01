#ifndef HYO_SPEAK_H
#define HYO_SPEAK_H
#include <stdint.h>
#define HYO_SPEAK_RATE  16000
#define HYO_SPEAK_WORDS 8
enum { HYO_SPEAK_BAD_VOICE = -1, HYO_SPEAK_BAD_TEXT = -2, HYO_SPEAK_TOO_LONG = -3 };
int hyo_speak_open(void *work, const uint8_t *voice, int size);
int32_t hyo_speak_say(void *work, const char *kana);
int hyo_speak_read(void *work, int16_t *pcm, int n);
#endif
