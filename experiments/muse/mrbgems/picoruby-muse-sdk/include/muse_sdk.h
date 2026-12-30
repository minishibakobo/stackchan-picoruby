#ifndef MUSE_SDK_DEFINED_H_
#define MUSE_SDK_DEFINED_H_

#include <stdbool.h>
#include <stdint.h>
#include <cJSON.h>

#ifdef __cplusplus
extern "C" {
#endif

#define MUSE_MAX_COMMANDS 8
#define MUSE_MAX_REQUESTS 8
#define MUSE_JSON_DEPTH 8

typedef struct {
  int slot;
  int command;
  const cJSON *params;
} muse_request_t;

/* VM task. Each call owns the cJSON trees it is given, whatever it returns. */
int MUSE_add_command(const char *name, const char *description, cJSON *required, cJSON *optional, uint32_t timeout_ms);
void MUSE_ready(void);
bool MUSE_take(muse_request_t *request);
bool MUSE_reply(int slot, cJSON *payload);
bool MUSE_fail(int slot, const char *code, const char *message);

/* SDK's session task. */
typedef void (*muse_command_visitor_t)(void *context, const char *name, const char *description,
                                       cJSON *required, cJSON *optional, uint32_t timeout_ms);
bool MUSE_each_command(muse_command_visitor_t visit, void *context);
bool MUSE_invoke(const char *command, const cJSON *params, uint64_t generation, const char *request_id);

#ifdef __cplusplus
}
#endif

#endif
