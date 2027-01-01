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

bool HOMEKIT_setup(const char *name, const char *setup_code, const char *setup_id, const char *version);
int HOMEKIT_add_switch(const char *name, bool on);
bool HOMEKIT_start(void);
bool HOMEKIT_take_write(homekit_write_t *write);
bool HOMEKIT_update(int switch_id, bool on);

#ifdef __cplusplus
}
#endif

#endif
