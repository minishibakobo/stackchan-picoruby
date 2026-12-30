#pragma GCC optimize("O3")
#define KOYORI_ESP_DSP
#include "koyori.cpp"
#include "KoyoriVoice.h"
#include "kana_c.h"
#include "stackchan_spoken.h"
#include "stackchan_voice.h"
#include "stackchan_voice_port.h"
#include "stackchan_table.h"

#include <atomic>
#include <cstdio>
#include <new>
#include <string>

extern "C" const uint32_t kana_dictionary[];
extern "C" const size_t kana_dictionary_bytes;

namespace {
constexpr unsigned readingFlags = KANA_SPOKEN | KANA_KEEP_ASCII | KANA_NUMBERS | KANA_GUESS_UNKNOWN;
constexpr size_t textBytes = 1024, longestPiece = 120, shortestPiece = 45, pieceStep = 15;
constexpr int silentBlocks = 14;

struct Desk {
  char text[textBytes];
  char kana[textBytes];
  kana_reader_t reader;
  kana_workspace_t work;
  alignas(koyori::Voice) unsigned char voice[sizeof(koyori::Voice)];
};

Desk *desk;
koyori::Voice *voice;
uint32_t *table;
int speaker = STACKCHAN_VOICE_KOYORI;
int rate = koyori::sampleRate;
std::atomic<int> state{STACKCHAN_VOICE_IDLE};
char problem[48];
koyori::Controls controls;

struct Timing {
  int64_t started, queued_until, in_write;
  int first_ms, kana_ms, spent_ms, samples, late, stack_free, internal_free, internal_least;
} timing;

bool speak(const int16_t *samples, int count) {
  const int64_t before = stackchan_voice_port_now_us();
  if (!timing.samples) timing.first_ms = int((before - timing.started) / 1000);
  if (timing.queued_until && before > timing.queued_until) timing.late++;
  if (!stackchan_voice_port_write(samples, count, rate)) return false;
  timing.in_write += stackchan_voice_port_now_us() - before;
  timing.queued_until = std::max(timing.queued_until, before) + int64_t(count) * 1000000 / rate;
  timing.samples += count;
  return true;
}

bool rest() {
  static const int16_t silence[128] = {};
  timing.queued_until = 0;
  for (int i = 0; i < silentBlocks; i++) {
    if (!stackchan_voice_port_write(silence, 128, rate)) return false;
  }
  return true;
}

int fail(const char *why) {
  if (stackchan_voice_port_was_cut()) return STACKCHAN_VOICE_CUT;
  snprintf(problem, sizeof problem, "%s", why);
  return STACKCHAN_VOICE_FAILED;
}

bool prepare(const char *kana, size_t bytes) {
  const std::string piece(kana, bytes);
  if (speaker == STACKCHAN_VOICE_KOYORI) return voice->prepare(piece);
  return stackchan_table_say(table, piece.c_str()) > 0;
}

bool play() {
  if (speaker == STACKCHAN_VOICE_KOYORI) return voice->play(speak, controls);
  int16_t samples[128];
  const int loudness = int(controls.gain * 1000 + .5f);
  while (const int count = hyo_speak_read(table, samples, 128)) {
    for (int i = 0; i < count; i++) samples[i] = int16_t(samples[i] * loudness / 1000);
    if (!speak(samples, count)) return false;
  }
  return true;
}

const char *why() { return speaker == STACKCHAN_VOICE_KOYORI ? voice->error().c_str() : "table"; }

int say() {
  const int status = kana_convert(&desk->reader, &desk->work, desk->text, desk->kana, sizeof desk->kana, readingFlags);
  timing.kana_ms = int((stackchan_voice_port_now_us() - timing.started) / 1000);
  if (status < 0) return fail("kana");
  stackchan_spoken_only(desk->kana);
  const char *rest_of_text = desk->kana;
  while (*rest_of_text) {
    size_t limit = longestPiece;
    size_t bytes = kana_chunk(rest_of_text, limit);
    bool readable;
    while (!(readable = prepare(rest_of_text, bytes)) && limit > shortestPiece) {
      limit -= pieceStep;
      bytes = kana_chunk(rest_of_text, limit);
    }
    rest_of_text += bytes;
    if (!readable) {
      snprintf(problem, sizeof problem, "%s", why());
      continue;
    }
    if (!play()) return fail(why());
    const int64_t before = stackchan_voice_port_now_us();
    if (!rest()) return fail("i2s");
    timing.in_write += stackchan_voice_port_now_us() - before;
  }
  return STACKCHAN_VOICE_DONE;
}

void job() {
  timing = {};
  problem[0] = 0;
  timing.started = stackchan_voice_port_now_us();
  const int result = say();
  stackchan_voice_port_finish();
  timing.spent_ms = int((stackchan_voice_port_now_us() - timing.started - timing.in_write) / 1000);
  stackchan_voice_port_memory(&timing.stack_free, &timing.internal_free, &timing.internal_least);
  state = result;
}

bool open_desk() {
  if (desk && desk->reader.ready) return true;
  if (!desk) desk = static_cast<Desk *>(stackchan_voice_port_alloc(sizeof(Desk)));
  return desk && kana_open(&desk->reader, kana_dictionary, kana_dictionary_bytes) == KANA_OK;
}

bool open_table() {
  if (!table) table = static_cast<uint32_t *>(stackchan_voice_port_alloc(STACKCHAN_TABLE_WORDS * sizeof(uint32_t)));
  return table && stackchan_table_open(table) == 0;
}

bool open_koyori() {
  if (voice) return true;
  if (!a34::H) a34::H = static_cast<float (*)[96]>(stackchan_voice_port_alloc(sizeof(float[a34::Max][96])));
  if (!a34::T) a34::T = static_cast<float (*)[96]>(stackchan_voice_port_alloc(sizeof(float[a34::Max][96])));
  if (!a34::input) a34::input = static_cast<float (*)[18]>(stackchan_voice_port_alloc(sizeof(float[a34::Max][18])));
  if (!a34::H || !a34::T || !a34::input) return false;
  voice = new (desk->voice) koyori::Voice;
  return true;
}

bool open() {
  return open_desk() && (speaker == STACKCHAN_VOICE_KOYORI ? open_koyori() : open_table());
}
}

bool stackchan_voice_choose(int which) {
  if (state == STACKCHAN_VOICE_WORKING || which < STACKCHAN_VOICE_KOYORI || which > STACKCHAN_VOICE_TABLE) return false;
  speaker = which;
  rate = which == STACKCHAN_VOICE_KOYORI ? int(koyori::sampleRate) : HYO_SPEAK_RATE;
  return true;
}

bool stackchan_voice_start(const char *text, int permille) {
  if (state == STACKCHAN_VOICE_WORKING || strlen(text) >= textBytes) return false;
  if (!open()) {
    state = fail("memory");
    return false;
  }
  strcpy(desk->text, text);
  controls.gain = permille / 1000.f;
  state = STACKCHAN_VOICE_WORKING;
  if (stackchan_voice_port_run(job)) return true;
  state = fail("task");
  return false;
}

int stackchan_voice_state(void) { return state; }

const char *stackchan_voice_report(void) {
  static const char *const names[] = {"idle", "working", "done", "failed", "cut"};
  static char line[256];
  const int now = state;
  if (now == STACKCHAN_VOICE_WORKING || now == STACKCHAN_VOICE_IDLE) return names[now];
  snprintf(line, sizeof line,
           "%s,error:%s,kana_ms:%d,first_ms:%d,speech_ms:%d,spent_ms:%d,late:%d,stack_free:%d,internal_free:%d,internal_least:%d",
           names[now], problem, timing.kana_ms, timing.first_ms, timing.samples / (rate / 1000), timing.spent_ms,
           timing.late, timing.stack_free, timing.internal_free, timing.internal_least);
  return line;
}
