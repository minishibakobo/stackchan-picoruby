#include "../include/stackchan_feeling.h"
#include "stackchan_feeling_model.h"

#include <math.h>
#include <stdint.h>
#include <string.h>

enum {
  LETTERS = 80,
  LABELS = 16,
  WIDTH = 64,
  HEADER = 32
};

typedef struct {
  int labels, width, hidden;
  uint32_t mask;
  float temperature, accept, table_scale, first_scale, second_scale;
  const char *names;
  const uint8_t *first_bias, *second_bias;
  const int8_t *first, *second, *table;
} feeling_model;

static int
open_model(feeling_model *m)
{
  const uint8_t *at = stackchan_feeling_model;
  uint32_t names;
  if (memcmp(at, "PIK1", 4) != 0) return 0;
  m->labels = at[4];
  m->mask = (1u << at[5]) - 1;
  m->width = at[6];
  m->hidden = at[7];
  if (m->labels > LABELS || m->width > WIDTH || m->hidden > WIDTH) return 0;
  memcpy(&names, at + 8, sizeof(names));
  memcpy(&m->temperature, at + 12, sizeof(float));
  memcpy(&m->accept, at + 16, sizeof(float));
  memcpy(&m->table_scale, at + 20, sizeof(float));
  memcpy(&m->first_scale, at + 24, sizeof(float));
  memcpy(&m->second_scale, at + 28, sizeof(float));
  at += HEADER;
  m->names = (const char *)at;
  at += names;
  m->first_bias = at;
  at += sizeof(float) * (size_t)m->hidden;
  m->second_bias = at;
  at += sizeof(float) * (size_t)m->labels;
  m->first = (const int8_t *)at;
  at += m->width * m->hidden;
  m->second = (const int8_t *)at;
  at += m->hidden * m->labels;
  m->table = (const int8_t *)at;
  at += (size_t)(m->mask + 1) * (size_t)m->width;
  return at == stackchan_feeling_model + sizeof(stackchan_feeling_model);
}

static uint32_t
next_letter(const uint8_t **at, const uint8_t *end)
{
  uint32_t c = *(*at)++;
  int more = c >= 0xF0 ? 3 : c >= 0xE0 ? 2 : c >= 0xC0 ? 1 : 0;
  if (more) c &= 0x3Fu >> more;
  while (more-- > 0 && *at < end) c = c << 6 | (*(*at)++ & 0x3Fu);
  return c;
}

static uint32_t
plain_letter(uint32_t c)
{
  if (c >= 0xFF01 && c <= 0xFF5E) c -= 0xFEE0;
  if (c <= 0x20 || c == 0x3000) return 0;
  if (c >= 'A' && c <= 'Z') return c + 32;
  if (c >= '0' && c <= '9') return '0';
  if (c >= 0x30A1 && c <= 0x30F6) return c - 0x60;
  return c;
}

static int
add_rows(const feeling_model *m, const uint32_t *letters, int count, int run, int16_t *sum)
{
  int rows = 0;
  for (int i = 0; i + run <= count; i++, rows++) {
    uint32_t h = 2166136261u ^ (uint32_t)run;
    for (int j = 0; j < run; j++) h = (h ^ letters[i + j]) * 16777619u;
    const int8_t *row = m->table + ((h ^ h >> 15) & m->mask) * (uint32_t)m->width;
    for (int j = 0; j < m->width; j++) sum[j] = (int16_t)(sum[j] + row[j]);
  }
  return rows;
}

static void
score(const feeling_model *m, const int16_t *sum, int rows, float *out)
{
  float middle[WIDTH];
  float scale = m->table_scale * m->first_scale / sqrtf((float)rows);
  memcpy(middle, m->first_bias, sizeof(float) * (size_t)m->hidden);
  for (int i = 0; i < m->width; i++) {
    float x = (float)sum[i] * scale;
    const int8_t *weight = m->first + i * m->hidden;
    for (int j = 0; j < m->hidden; j++) middle[j] += x * (float)weight[j];
  }
  memcpy(out, m->second_bias, sizeof(float) * (size_t)m->labels);
  for (int i = 0; i < m->hidden; i++) {
    if (middle[i] <= 0) continue;
    float x = middle[i] * m->second_scale;
    const int8_t *weight = m->second + i * m->labels;
    for (int j = 0; j < m->labels; j++) out[j] += x * (float)weight[j];
  }
}

const char *
stackchan_feeling_choose(const char *text, size_t length)
{
  static feeling_model model;
  uint32_t letters[LETTERS + 2] = {1};
  int16_t sum[WIDTH] = {0};
  float scores[LABELS];
  const uint8_t *at = (const uint8_t *)text, *end = at + length;
  int count = 1, best = 0;
  if (!model.labels && !open_model(&model)) {
    model.labels = 0;
    return NULL;
  }
  while (at < end && count <= LETTERS) {
    uint32_t c = plain_letter(next_letter(&at, end));
    if (c) letters[count++] = c;
  }
  if (count == 1) return NULL;
  letters[count++] = 2;
  int rows = add_rows(&model, letters + 1, count - 2, 1, sum);
  rows += add_rows(&model, letters, count, 2, sum);
  rows += add_rows(&model, letters, count, 3, sum);
  score(&model, sum, rows, scores);
  for (int i = 1; i < model.labels; i++) if (scores[i] > scores[best]) best = i;
  float total = 0;
  for (int i = 0; i < model.labels; i++) total += expf((scores[i] - scores[best]) / model.temperature);
  if (1 / total < model.accept) return NULL;
  const char *name = model.names;
  while (best-- > 0) name += strlen(name) + 1;
  return name;
}

#if defined(PICORB_VM_MRUBY)
#include "mruby/stackchan_feeling.c"
#endif
