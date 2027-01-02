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
  HOMEKIT_LIGHT,
  HOMEKIT_COLOR_LIGHT,
} homekit_kind_t;

// The values of a service, in this order: what it shows, or on or off. A light also has brightness, hue and saturation.
#define HOMEKIT_MAX_VALUES 4

typedef struct {
  int id;
  int count;
  float values[HOMEKIT_MAX_VALUES];
} homekit_write_t;

bool HOMEKIT_setup(const char *name, const char *setup_code, const char *setup_id, const char *version);
int HOMEKIT_add(homekit_kind_t kind, const char *name, const float values[HOMEKIT_MAX_VALUES]);
bool HOMEKIT_start(void);
bool HOMEKIT_take_write(homekit_write_t *write);
// A value that is NAN stays as it is.
bool HOMEKIT_update(int id, const float values[HOMEKIT_MAX_VALUES]);

#ifdef __cplusplus
}
#endif

#endif
