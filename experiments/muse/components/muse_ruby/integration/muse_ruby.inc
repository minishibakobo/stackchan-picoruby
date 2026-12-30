static void muse_ruby_add(void *context, const char *name, const char *description,
                          cJSON *required, cJSON *optional, uint32_t timeout_ms) {
    cJSON *commands = static_cast<cJSON *>(context);
    if (cJSON_GetObjectItem(commands, name)) {
        ESP_LOGE(TAG, "%s is a command of the SDK: the Ruby block is not offered", name);
        cJSON_Delete(required);
        cJSON_Delete(optional);
        return;
    }
    add_command(commands, name, description, required, optional);
    cJSON_AddNumberToObject(cJSON_GetObjectItem(commands, name), "timeout_ms", timeout_ms);
}

static void muse_ruby_register(cJSON *commands) {
    if (!MUSE_each_command(muse_ruby_add, commands)) {
        ESP_LOGW(TAG, "Ruby had not reached Muse.run: its later commands wait for the next session");
    }
}

static bool muse_ruby_invoke(const char *command, cJSON *params,
                             noise_ctrl_session_generation_t generation, const char *request_id) {
    return MUSE_invoke(command, params, generation, request_id);
}
