#ifndef STACKCHAN_HOME_H
#define STACKCHAN_HOME_H

#include <stdbool.h>

#define STACKCHAN_HOME_SETUP_CODE_SIZE 11

bool stackchan_home_is_home(void);
bool stackchan_home_restart_as(bool home);
bool stackchan_home_online(void);
bool stackchan_home_setup_code(char code[STACKCHAN_HOME_SETUP_CODE_SIZE]);
void stackchan_home_press(void);

#endif
