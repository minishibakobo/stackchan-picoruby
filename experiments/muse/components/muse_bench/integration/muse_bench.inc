#ifdef MUSE_BENCH_RUBY
#include <muse_ruby.inc>
#endif

// What the control session does with one inbound control message and one queued result, without its TLS and Noise.
static void process_inbound_body_chunk(ConstByteSpan data, noise_ctrl_session_generation_t session_generation);
static char *wrap_result_json(const char *request_id, cJSON *result);

extern "C" bool muse_bench_ready(void) {
    return s_result_q != nullptr;
}

extern "C" char *muse_bench_register(void) {
    return build_register_json();
}

extern "C" void muse_bench_inbound(const uint8_t *prefixed, size_t len, uint64_t generation) {
    process_inbound_body_chunk(ConstByteSpan(prefixed, len), generation);
}

extern "C" char *muse_bench_outbound(uint64_t generation) {
    pending_result pr;
    while (xQueueReceive(s_result_q, &pr, 0) == pdTRUE) {
        char *json = nullptr;
        if (noise_ctrl_session_is_current(pr.session_generation, generation)) {
            json = wrap_result_json(pr.request_id, pr.result);
        } else {
            ESP_LOGW(TAG, "dropping invoke result from stale control session");
            cJSON_Delete(pr.result);
        }
        free(pr.request_id);
        if (json) return json;
    }
    return nullptr;
}

// What run_session() allocates, in its order.
extern "C" int muse_bench_session_buffers(const size_t **sizes) {
    static const size_t all[] = {WS_HEADROOM + WS_BUF_SIZE, WS_RX_BUF_SIZE, OUT_SVC_SCRATCH, OUT_ENV_SCRATCH, SR_SCRATCH,
#if !INBOUND_IN_PLACE
                                 SVC_FRAME_SCRATCH,
#endif
    };
    *sizes = all;
    return sizeof(all) / sizeof(all[0]);
}
