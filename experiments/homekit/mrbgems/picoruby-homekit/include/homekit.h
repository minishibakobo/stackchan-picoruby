#ifndef HOMEKIT_DEFINED_H_
#define HOMEKIT_DEFINED_H_

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
  int switch_id;
  bool on;
} homekit_write_t;

bool HOMEKIT_setup(const char *name, const char *setup_code, const char *setup_id);
int HOMEKIT_add_switch(const char *name);
bool HOMEKIT_start(void);
bool HOMEKIT_take_write(homekit_write_t *write);

#ifdef __cplusplus
}
#endif

#endif
