#include <stdio.h>

#include "../include/stackchan_aec.h"
#include "esp_aec.h"
#include "esp_aec_iface.h"
#include "esp_heap_caps.h"

#define SAMPLE_RATE   16000
#define FILTER_LENGTH 4

extern const esp_aec_iface_t esp_aec_sr_s16;

static aec_handle_t *canceller = NULL;

const esp_aec_iface_t *
esp_aec_handle_from_mode(aec_mode_t mode)
{
  return mode == AEC_MODE_FD_LOW_COST ? &esp_aec_sr_s16 : NULL;
}

bool
stackchan_aec_open(int level, int filter_length)
{
  if (canceller == NULL) {
    aec_config_t config = {
      .mic_num = 1,
      .ref_num = 1,
      .out_num = 1,
      .filter_length = filter_length,
      .sample_rate = SAMPLE_RATE,
      .caps = MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT,
      .mode = AEC_MODE_FD_LOW_COST,
      .nlp_level = (aec_nlp_level_t)level,
    };
    canceller = aec_create_from_config(&config);
  }
  if (canceller == NULL) return false;
  if (aec_get_chunksize(canceller) != STACKCHAN_AEC_FRAMES) {
    stackchan_aec_close();
    return false;
  }
  aec_set_nlp_level(canceller, (aec_nlp_level_t)level);
  return true;
}

void
stackchan_aec_run(int16_t *mic, int16_t *reference, int16_t *cleaned)
{
  aec_process(canceller, mic, reference, cleaned);
}

void
stackchan_aec_close(void)
{
  if (canceller == NULL) return;
  aec_destroy(canceller);
  canceller = NULL;
}

const char *
stackchan_aec_rehearse(void)
{
  static char line[48];
  const size_t internal = heap_caps_get_free_size(MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT);
  const size_t psram = heap_caps_get_free_size(MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT);
  if (canceller != NULL || !stackchan_aec_open(AEC_NLP_LEVEL_AGGR, FILTER_LENGTH)) return "closed";
  snprintf(line, sizeof line, "internal:%d,psram:%d",
           (int)(internal - heap_caps_get_free_size(MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT)),
           (int)(psram - heap_caps_get_free_size(MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT)));
  stackchan_aec_close();
  return line;
}

#include "mruby/stackchan_aec.c"
