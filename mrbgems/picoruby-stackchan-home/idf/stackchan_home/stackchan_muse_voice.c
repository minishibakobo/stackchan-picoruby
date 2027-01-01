#include "stackchan_call_port.h"

#include <esp_log.h>
#include <link_pairing.h>
#include <muse_chat.h>
#include <muse_voice_call.h>
#include <stackchan_call.h>
#include <voice.h>
#include <voice_muse_chat.h>

static const char *TAG = "stackchan_call";

bool
stackchan_call_port_ready(void)
{
  return muse_voice_call_ready() && !link_pairing_confirmation_required();
}

void
stackchan_call_port_begin(void)
{
  ESP_LOGI(TAG, "started");
  muse_voice_call_start();
}

void
stackchan_call_port_end(void)
{
  muse_voice_call_end();
}

stackchan_call_event_t
stackchan_call_port_event(void)
{
  char text[96];
  switch (muse_voice_call_event(text, sizeof(text))) {
  case MUSE_VOICE_CALL_EV_NONE:
    return STACKCHAN_CALL_NOTHING;
  case MUSE_VOICE_CALL_EV_ENDED:
    ESP_LOGI(TAG, "ended: %s", text);
    return STACKCHAN_CALL_ENDED;
  default:
    return STACKCHAN_CALL_LIVE;
  }
}

size_t
stackchan_call_port_read(int16_t *samples, size_t room, bool *flushed)
{
  return muse_voice_call_read_paced(samples, room, flushed);
}

void
stackchan_call_port_send(const int16_t *samples, size_t count)
{
  muse_voice_call_audio(samples, count);
}

void
voice_init(void)
{
  voice_chat_refresh();
  muse_chat_start();
}

bool
voice_wifi_busy(void)
{
  return stackchan_call_is_on();
}

cJSON *
voice_configure_command(cJSON *params)
{
  cJSON *result = cJSON_CreateObject();
  cJSON *error = cJSON_AddObjectToObject(result, "error");
  cJSON_AddBoolToObject(result, "ok", false);
  cJSON_AddStringToObject(error, "code", "not_supported");
  cJSON_AddStringToObject(error, "message", "the robot's app sets the volume");
  return result;
}

bool
voice_volume_word(const char *line)
{
  return false;
}
