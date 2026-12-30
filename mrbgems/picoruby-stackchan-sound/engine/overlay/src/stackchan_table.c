#include "stackchan_table.h"
#include "m-mio-net-5297.h"

int
stackchan_table_open(uint32_t *work)
{
  return hyo_speak_open(work, hyo_voice_data, sizeof hyo_voice_data);
}

int
stackchan_table_say(uint32_t *work, const char *kana)
{
  char *reading = (char *)(work + HYO_SPEAK_WORDS);
  int made = HYO_SPEAK_BAD_TEXT;
  for (int alone = 0; alone < 2 && made == HYO_SPEAK_BAD_TEXT; alone++) {
    if (!stackchan_reading_of(kana, reading, alone)) return HYO_SPEAK_TOO_LONG;
    made = (int)hyo_speak_say(work, reading);
  }
  return made;
}
