#ifndef LIVE_DOOR_H
#define LIVE_DOOR_H
#include <stdbool.h>
#include <stdint.h>

#define LIVE_DOOR_TRIES     3
#define LIVE_DOOR_NO_NUMBER (-1)

typedef enum {
  LIVE_DOOR_SHUT,
  LIVE_DOOR_ASK,
  LIVE_DOOR_IN,
} live_door_t;

#ifdef __cplusplus
extern "C" {
#endif
void live_door_open(void);
void live_door_shut(void);
bool live_door_is_open(void);
live_door_t live_door_knock(bool encrypted, bool authenticated, int key_bytes);
uint32_t live_door_ask(uint32_t random);
void live_door_answered(void);
int live_door_number(void);
int live_door_asked(void);
#ifdef __cplusplus
}
#endif
#endif
