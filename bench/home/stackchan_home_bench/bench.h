#ifndef STACKCHAN_HOME_BENCH_H
#define STACKCHAN_HOME_BENCH_H

#include <cJSON.h>
#include <esp_heap_caps.h>
#include <stdbool.h>

#define INTERNAL (MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT)

void say(const char *format, ...) __attribute__((format(printf, 1, 2)));
bool bench_network_up(int *took);
void bench_session(const cJSON *request);
void bench_say_low(void);
void bench_call(bool wanted);
void bench_say_call(void);
void bench_tunnel(void);

#endif
