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

#include <string.h>
#include <freertos/FreeRTOS.h>
#include <freertos/queue.h>
#include <freertos/semphr.h>
#include <freertos/task.h>
#include <hap.h>
#include <hap_apple_chars.h>
#include <hap_apple_servs.h>

#define WRITE_QUEUE_LENGTH 16
#define MAX_SERVICES 8
#define START_TASK_STACK 4096

#ifndef HOMEKIT_TRANSPORT
#define HOMEKIT_TRANSPORT HAP_TRANSPORT_WIFI
#endif

static QueueHandle_t writes;
static hap_acc_t *accessory;
static struct {
  homekit_kind_t kind;
  hap_char_t *value;
} services[MAX_SERVICES];
static int service_count;

static int
identify(hap_acc_t *acc)
{
  return HAP_SUCCESS;
}

static int
on_switch_write(hap_write_data_t write_data[], int count, void *serv_priv, void *write_priv)
{
  int ret = HAP_SUCCESS;
  for (int i = 0; i < count; i++) {
    hap_write_data_t *write = &write_data[i];
    if (strcmp(hap_char_get_type_uuid(write->hc), HAP_CHAR_UUID_ON) != 0) {
      *(write->status) = HAP_STATUS_RES_ABSENT;
      ret = HAP_FAIL;
      continue;
    }
    homekit_write_t queued = { .switch_id = (int)(intptr_t)serv_priv, .on = write->val.b };
    if (xQueueSend(writes, &queued, 0) != pdTRUE) {
      *(write->status) = HAP_STATUS_RES_BUSY;
      ret = HAP_FAIL;
      continue;
    }
    hap_char_update_val(write->hc, &write->val);
    *(write->status) = HAP_STATUS_SUCCESS;
  }
  return ret;
}

bool
HOMEKIT_setup(const char *name, const char *setup_code, const char *setup_id, const char *version)
{
  if (accessory) return false;
  if (!writes) writes = xQueueCreate(WRITE_QUEUE_LENGTH, sizeof(homekit_write_t));
  if (!writes || hap_init(HOMEKIT_TRANSPORT) != HAP_SUCCESS) return false;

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
create_service(homekit_kind_t kind, float value, const char **uuid)
{
  switch (kind) {
    case HOMEKIT_SWITCH:
      *uuid = HAP_CHAR_UUID_ON;
      return hap_serv_switch_create(value != 0);
    case HOMEKIT_MOTION_SENSOR:
      *uuid = HAP_CHAR_UUID_MOTION_DETECTED;
      return hap_serv_motion_sensor_create(value != 0);
    case HOMEKIT_TEMPERATURE_SENSOR:
      *uuid = HAP_CHAR_UUID_CURRENT_TEMPERATURE;
      return hap_serv_temperature_sensor_create(value);
    case HOMEKIT_HUMIDITY_SENSOR:
      *uuid = HAP_CHAR_UUID_CURRENT_RELATIVE_HUMIDITY;
      return hap_serv_humidity_sensor_create(value);
    case HOMEKIT_CONTACT_SENSOR:
      *uuid = HAP_CHAR_UUID_CONTACT_SENSOR_STATE;
      return hap_serv_contact_sensor_create(contact_state(value));
  }
  return NULL;
}

int
HOMEKIT_add(homekit_kind_t kind, const char *name, float value)
{
  if (!accessory || service_count == MAX_SERVICES) return -1;
  const char *uuid;
  hap_serv_t *service = create_service(kind, value, &uuid);
  if (!service) return -1;
  if (hap_serv_add_char(service, hap_char_name_create((char *)name)) != HAP_SUCCESS) {
    hap_serv_delete(service);
    return -1;
  }
  hap_char_t *characteristic = hap_serv_get_char_by_uuid(service, uuid);
  if (kind == HOMEKIT_SWITCH) {
    hap_serv_set_priv(service, (void *)(intptr_t)service_count);
    hap_serv_set_write_cb(service, on_switch_write);
  }
  // The SDK starts at 0 degrees and refuses anything colder.
  if (kind == HOMEKIT_TEMPERATURE_SENSOR) hap_char_float_set_constraints(characteristic, -100.0, 100.0, 0.1);
  hap_acc_add_serv(accessory, service);
  services[service_count].kind = kind;
  services[service_count].value = characteristic;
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
  return writes && xQueueReceive(writes, write, 0) == pdTRUE;
}

bool
HOMEKIT_update(int id, float value)
{
  if (id < 0 || id >= service_count) return false;
  homekit_kind_t kind = services[id].kind;
  hap_val_t val = { 0 };
  if (kind == HOMEKIT_SWITCH || kind == HOMEKIT_MOTION_SENSOR) val.b = value != 0;
  else if (kind == HOMEKIT_CONTACT_SENSOR) val.i = contact_state(value);
  else val.f = value;
  return hap_char_update_val(services[id].value, &val) == HAP_SUCCESS;
}
