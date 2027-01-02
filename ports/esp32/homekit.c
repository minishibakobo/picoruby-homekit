/*
 * Parts of this file are adapted from the examples of esp-homekit-sdk
 * (https://github.com/espressif/esp-homekit-sdk), under the license below.
 *
 * ESPRESSIF MIT License
 *
 * Copyright (c) 2018 <ESPRESSIF SYSTEMS (SHANGHAI) PTE LTD>
 *
 * Permission is hereby granted for use on ESPRESSIF SYSTEMS products only, in which case,
 * it is free of charge, to any person obtaining a copy of this software and associated
 * documentation files (the "Software"), to deal in the Software without restriction, including
 * without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense,
 * and/or sell copies of the Software, and to permit persons to whom the Software is furnished
 * to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in all copies or
 * substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
 * FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
 * COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
 * IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
 * CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
 *
 */
#include "../../include/homekit.h"

#include <math.h>
#include <string.h>
#include <freertos/FreeRTOS.h>
#include <freertos/queue.h>
#include <freertos/semphr.h>
#include <freertos/task.h>
#include <hap.h>
#include <hap_apple_chars.h>
#include <hap_apple_servs.h>

#define MAX_SERVICES 8
// Switches leave a place for every light, so a light always gets in.
#define WRITE_QUEUE_LENGTH (16 + MAX_SERVICES)
#define START_TASK_STACK 4096
// The SDK drops the news of a change when more than this many wait. It sends them in one message of 1024 bytes, which
// has room for about 25.
#define MAX_WAITING_CHANGES 20

#ifndef HOMEKIT_TRANSPORT
#define HOMEKIT_TRANSPORT HAP_TRANSPORT_WIFI
#endif

typedef struct {
  int id;
  bool on;
} queued_write_t;

static QueueHandle_t writes;
static SemaphoreHandle_t lock;
static hap_acc_t *accessory;
static struct {
  homekit_kind_t kind;
  int count;
  hap_char_t *values[HOMEKIT_MAX_VALUES];
  bool queued;
} services[MAX_SERVICES];
static int service_count;

static bool
is_light(int id)
{
  return services[id].kind == HOMEKIT_LIGHT || services[id].kind == HOMEKIT_COLOR_LIGHT;
}

static int
identify(hap_acc_t *acc)
{
  return HAP_SUCCESS;
}

// Every write to a switch waits for its turn. A light waits once, and then gives what it shows at that time.
static bool
queue_write(int id, bool on)
{
  if (is_light(id)) {
    if (services[id].queued) return true;
    services[id].queued = true;
  } else if (uxQueueSpacesAvailable(writes) <= MAX_SERVICES) {
    return false;
  }
  queued_write_t queued = { .id = id, .on = on };
  return xQueueSend(writes, &queued, 0) == pdTRUE;
}

static bool
is_value_of(int id, hap_char_t *characteristic)
{
  for (int i = 0; i < services[id].count; i++) {
    if (services[id].values[i] == characteristic) return true;
  }
  return false;
}

static int
on_write(hap_write_data_t write_data[], int count, void *serv_priv, void *write_priv)
{
  int id = (int)(intptr_t)serv_priv;
  int ret = HAP_SUCCESS;
  xSemaphoreTake(lock, portMAX_DELAY);
  for (int i = 0; i < count; i++) {
    hap_write_data_t *write = &write_data[i];
    if (!is_value_of(id, write->hc)) {
      *(write->status) = HAP_STATUS_RES_ABSENT;
      ret = HAP_FAIL;
    } else if (!queue_write(id, write->val.b)) {
      *(write->status) = HAP_STATUS_RES_BUSY;
      ret = HAP_FAIL;
    } else {
      hap_char_update_val(write->hc, &write->val);
      *(write->status) = HAP_STATUS_SUCCESS;
    }
  }
  xSemaphoreGive(lock);
  return ret;
}

bool
HOMEKIT_setup(const char *name, const char *setup_code, const char *setup_id, const char *version)
{
  if (accessory) return false;
  if (!writes) writes = xQueueCreate(WRITE_QUEUE_LENGTH, sizeof(queued_write_t));
  if (!lock) lock = xSemaphoreCreateMutex();
  if (!writes || !lock) return false;
  hap_cfg_t config;
  hap_get_config(&config);
  config.max_event_notif_chars = MAX_WAITING_CHANGES;
  hap_set_config(&config);
  if (hap_init(HOMEKIT_TRANSPORT) != HAP_SUCCESS) return false;

  hap_acc_cfg_t cfg = {
    .name = (char *)name,
    .manufacturer = "PicoRuby",
    .model = "picoruby-homekit",
    .serial_num = "0001",
    .fw_rev = (char *)version,
    .hw_rev = "1.0",
    .pv = "1.1.0",
    .identify_routine = identify,
    .cid = HAP_CID_SWITCH,
  };
  accessory = hap_acc_create(&cfg);
  if (!accessory) return false;

  uint8_t product_data[] = { 'E', 'S', 'P', '3', '2', 'H', 'A', 'P' };
  hap_acc_add_product_data(accessory, product_data, sizeof(product_data));
  hap_set_setup_code(setup_code);
  return hap_set_setup_id(setup_id) == HAP_SUCCESS;
}

// HomeKit says 1 for open, as the program does with true.
static uint8_t
contact_state(float value)
{
  return value != 0;
}

static hap_serv_t *
create_service(homekit_kind_t kind, const float values[])
{
  switch (kind) {
    case HOMEKIT_SWITCH:
      return hap_serv_switch_create(values[0] != 0);
    case HOMEKIT_MOTION_SENSOR:
      return hap_serv_motion_sensor_create(values[0] != 0);
    case HOMEKIT_TEMPERATURE_SENSOR:
      return hap_serv_temperature_sensor_create(values[0]);
    case HOMEKIT_HUMIDITY_SENSOR:
      return hap_serv_humidity_sensor_create(values[0]);
    case HOMEKIT_CONTACT_SENSOR:
      return hap_serv_contact_sensor_create(contact_state(values[0]));
    case HOMEKIT_LIGHT:
    case HOMEKIT_COLOR_LIGHT:
      return hap_serv_lightbulb_create(values[0] != 0);
  }
  return NULL;
}

static bool
add_char(hap_serv_t *service, hap_char_t *characteristic)
{
  return characteristic && hap_serv_add_char(service, characteristic) == HAP_SUCCESS;
}

int
HOMEKIT_add(homekit_kind_t kind, const char *name, const float values[HOMEKIT_MAX_VALUES])
{
  static const char *const first[] = {
    [HOMEKIT_SWITCH] = HAP_CHAR_UUID_ON,
    [HOMEKIT_MOTION_SENSOR] = HAP_CHAR_UUID_MOTION_DETECTED,
    [HOMEKIT_TEMPERATURE_SENSOR] = HAP_CHAR_UUID_CURRENT_TEMPERATURE,
    [HOMEKIT_HUMIDITY_SENSOR] = HAP_CHAR_UUID_CURRENT_RELATIVE_HUMIDITY,
    [HOMEKIT_CONTACT_SENSOR] = HAP_CHAR_UUID_CONTACT_SENSOR_STATE,
    [HOMEKIT_LIGHT] = HAP_CHAR_UUID_ON,
    [HOMEKIT_COLOR_LIGHT] = HAP_CHAR_UUID_ON,
  };
  static const char *const light[] = { HAP_CHAR_UUID_BRIGHTNESS, HAP_CHAR_UUID_HUE, HAP_CHAR_UUID_SATURATION };

  if (!accessory || service_count == MAX_SERVICES) return -1;
  hap_serv_t *service = create_service(kind, values);
  if (!service) return -1;
  int count = kind == HOMEKIT_COLOR_LIGHT ? 4 : kind == HOMEKIT_LIGHT ? 2 : 1;
  bool added = add_char(service, hap_char_name_create((char *)name));
  if (count > 1) added = added && add_char(service, hap_char_brightness_create((int)values[1]));
  if (count > 2) {
    added = added && add_char(service, hap_char_hue_create(values[2])) &&
            add_char(service, hap_char_saturation_create(values[3]));
  }
  if (!added) {
    hap_serv_delete(service);
    return -1;
  }

  services[service_count].kind = kind;
  services[service_count].count = count;
  services[service_count].values[0] = hap_serv_get_char_by_uuid(service, first[kind]);
  for (int i = 1; i < count; i++) {
    services[service_count].values[i] = hap_serv_get_char_by_uuid(service, light[i - 1]);
  }
  if (kind == HOMEKIT_SWITCH || is_light(service_count)) {
    hap_serv_set_priv(service, (void *)(intptr_t)service_count);
    hap_serv_set_write_cb(service, on_write);
  }
  // The SDK starts at 0 degrees and refuses anything colder.
  if (kind == HOMEKIT_TEMPERATURE_SENSOR) {
    hap_char_float_set_constraints(services[service_count].values[0], -100.0, 100.0, 0.1);
  }
  hap_acc_add_serv(accessory, service);
  return service_count++;
}

typedef struct {
  SemaphoreHandle_t done;
  int result;
} start_request_t;

static void
start_task(void *arg)
{
  start_request_t *request = arg;
  hap_add_accessory(accessory);
  request->result = hap_start();
  xSemaphoreGive(request->done);
  vTaskDelete(NULL);
}

bool
HOMEKIT_start(void)
{
  if (!accessory) return false;
  start_request_t request = { .done = xSemaphoreCreateBinary(), .result = HAP_FAIL };
  if (!request.done) return false;
  if (xTaskCreate(start_task, "homekit_start", START_TASK_STACK, &request, uxTaskPriorityGet(NULL), NULL) == pdPASS) {
    xSemaphoreTake(request.done, portMAX_DELAY);
  }
  vSemaphoreDelete(request.done);
  hap_set_debug_level(HAP_DEBUG_LEVEL_WARN);
  return request.result == HAP_SUCCESS;
}

bool
HOMEKIT_take_write(homekit_write_t *write)
{
  queued_write_t queued;
  if (!writes || xQueueReceive(writes, &queued, 0) != pdTRUE) return false;
  write->id = queued.id;
  write->count = services[queued.id].count;
  write->values[0] = queued.on;
  if (!is_light(queued.id)) return true;

  xSemaphoreTake(lock, portMAX_DELAY);
  services[queued.id].queued = false;
  hap_char_t **values = services[queued.id].values;
  write->values[0] = hap_char_get_val(values[0])->b;
  write->values[1] = hap_char_get_val(values[1])->i;
  for (int i = 2; i < write->count; i++) {
    write->values[i] = hap_char_get_val(values[i])->f;
  }
  xSemaphoreGive(lock);
  return true;
}

static hap_val_t
to_val(homekit_kind_t kind, int index, float value)
{
  hap_val_t val = { 0 };
  if (index == 1) val.i = (int)value;
  else if (index > 1 || kind == HOMEKIT_TEMPERATURE_SENSOR || kind == HOMEKIT_HUMIDITY_SENSOR) val.f = value;
  else if (kind == HOMEKIT_CONTACT_SENSOR) val.i = contact_state(value);
  else val.b = value != 0;
  return val;
}

bool
HOMEKIT_update(int id, const float values[HOMEKIT_MAX_VALUES])
{
  if (id < 0 || id >= service_count) return false;
  bool updated = true;
  xSemaphoreTake(lock, portMAX_DELAY);
  for (int i = 0; i < services[id].count; i++) {
    if (isnan(values[i])) continue;
    hap_val_t val = to_val(services[id].kind, i, values[i]);
    if (hap_char_update_val(services[id].values[i], &val) != HAP_SUCCESS) updated = false;
  }
  xSemaphoreGive(lock);
  return updated;
}
