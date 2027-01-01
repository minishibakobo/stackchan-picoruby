#ifndef STACKCHAN_READING_H
#define STACKCHAN_READING_H
#include <stdbool.h>
#include <string.h>

#define STACKCHAN_READING_BYTES 1024

typedef struct {
  char *to, *end;
  bool fits, voiced, asks, waits;
} stackchan_reading_t;

static inline void
stackchan_reading_put_code(stackchan_reading_t *r, unsigned code)
{
  const char bytes[] = {(char)(0xE0 | code >> 12), (char)(0x80 | (code >> 6 & 63)), (char)(0x80 | (code & 63))};
  if (r->end - r->to < 4 + (int)sizeof bytes) {
    r->fits = false;
    return;
  }
  if (r->waits) *r->to++ = '_';
  r->waits = false;
  memcpy(r->to, bytes, sizeof bytes);
  r->to += sizeof bytes;
}

static inline void
stackchan_reading_put_kana(stackchan_reading_t *r, unsigned code, bool alone)
{
  if (code >= 0x3041 && code <= 0x3096) code += 0x60;
  if (code == 0x30F5) code = 0x30AB;
  if (code == 0x30F6) code = 0x30B1;
  if (code == 0x30FC) {
    if (r->voiced && !r->waits) stackchan_reading_put_code(r, code);
    return;
  }
  if (code < 0x30A1 || code > 0x30F4) return;
  if (code == 0x30EE) code = 0x30EF;
  if (alone && (code == 0x30E3 || code == 0x30E5 || code == 0x30E7)) code++;
  stackchan_reading_put_code(r, code);
  r->voiced = code != 0x30C3 && r->fits;
}

static inline unsigned
stackchan_reading_next_code(const char **text)
{
  const unsigned char *at = (const unsigned char *)*text;
  unsigned code = *at++;
  int more = code >= 0xF0 ? 3 : code >= 0xE0 ? 2 : code >= 0xC0 ? 1 : 0;
  code &= more ? 0x3F >> more : 0x7F;
  while (more-- && (*at & 0xC0) == 0x80) code = code << 6 | (*at++ & 0x3F);
  *text = (const char *)at;
  return code;
}

static inline bool
stackchan_reading_of(const char *text, char *to, bool alone)
{
  static const char *const names[] = {
    "エー", "ビー", "シー", "ディー", "イー", "エフ", "ジー", "エイチ", "アイ", "ジェー", "ケー", "エル", "エム",
    "エヌ", "オー", "ピー", "キュー", "アール", "エス", "ティー", "ユー", "ブイ", "ダブリュー", "エックス", "ワイ", "ゼット",
    "ゼロ", "イチ", "ニー", "サン", "ヨン", "ゴー", "ロク", "ナナ", "ハチ", "キュー"
  };
  stackchan_reading_t r = {.to = to, .end = to + STACKCHAN_READING_BYTES, .fits = true};
  while (*text) {
    unsigned code = stackchan_reading_next_code(&text);
    if (code >= 0xFF01 && code <= 0xFF5E) code -= 0xFEE0;
    if (code >= 'a' && code <= 'z') code -= 'a' - 'A';
    const char *name = code >= 'A' && code <= 'Z' ? names[code - 'A'] : code >= '0' && code <= '9' ? names[26 + code - '0'] : NULL;
    if (name) while (*name) stackchan_reading_put_kana(&r, stackchan_reading_next_code(&name), false);
    else stackchan_reading_put_kana(&r, code, alone);
    if (code == 0x3001 || code == 0x3002 || (code > 0 && code < 0x80 && strchr(",.!?:;", (int)code))) r.waits = r.to != to;
    if (code > ' ') r.asks = code == '?';
  }
  if (r.asks) *r.to++ = '?';
  *r.to = 0;
  return r.fits;
}

#endif
