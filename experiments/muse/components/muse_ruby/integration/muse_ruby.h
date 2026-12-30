#pragma once
#include <muse_sdk.h>

static void muse_ruby_register(cJSON *commands);
static bool muse_ruby_invoke(const char *command, cJSON *params,
                             noise_ctrl_session_generation_t generation, const char *request_id);
#define PRODUCT_CONTROL_REGISTER_COMMANDS muse_ruby_register
#define PRODUCT_CONTROL_INVOKE muse_ruby_invoke
