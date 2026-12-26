#ifndef STACKCHAN_SPOKEN_H
#define STACKCHAN_SPOKEN_H
#include <stdbool.h>
#include <string.h>

static inline bool
stackchan_spoken_has_sound(const char *at, size_t bytes)
{
  static const char ascii[] = " \t\r\n,.!:;()[]\"'?~-+*=%#&@/<>$_";
  static const char *const others[] = {
    "ー", "〜", "　", "、", "。", "・", "…", "「", "」", "『", "』", "【", "】", "“", "”", "！", "？", "，", "．", "：", "；",
    "（", "）", "−", "×", "÷", "°", "℃", "Ω", "¥", "％", "＋", "＝", "＆", "＃", "＠", "／"
  };
  if (bytes == 1)
    return (*at >= '0' && *at <= '9') || (*at >= 'A' && *at <= 'Z') || (*at >= 'a' && *at <= 'z') || strchr(ascii, *at);
  if (bytes == 3 && memcmp(at, "ぁ", 3) >= 0 && memcmp(at, "ゖ", 3) <= 0) return true;
  for (size_t i = 0; i < sizeof others / sizeof *others; i++)
    if (strlen(others[i]) == bytes && !memcmp(at, others[i], bytes)) return true;
  return false;
}

static inline void
stackchan_spoken_only(char *text)
{
  char *to = text;
  for (const char *at = text; *at;) {
    size_t bytes = 1;
    while ((at[bytes] & 0xC0) == 0x80) bytes++;
    if (stackchan_spoken_has_sound(at, bytes)) {
      memmove(to, at, bytes);
      to += bytes;
    }
    at += bytes;
  }
  *to = 0;
}

#endif
