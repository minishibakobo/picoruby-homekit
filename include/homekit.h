#ifndef HOMEKIT_DEFINED_H_
#define HOMEKIT_DEFINED_H_

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
  HOMEKIT_SWITCH,
  HOMEKIT_MOTION_SENSOR,
  HOMEKIT_TEMPERATURE_SENSOR,
  HOMEKIT_HUMIDITY_SENSOR,
  HOMEKIT_CONTACT_SENSOR,
} homekit_kind_t;

typedef struct {
  int switch_id;
  bool on;
} homekit_write_t;

bool HOMEKIT_setup(const char *name, const char *setup_code, const char *setup_id, const char *version);
int HOMEKIT_add(homekit_kind_t kind, const char *name, float value);
bool HOMEKIT_start(void);
bool HOMEKIT_take_write(homekit_write_t *write);
bool HOMEKIT_update(int id, float value);

#ifdef __cplusplus
}
#endif

#endif
