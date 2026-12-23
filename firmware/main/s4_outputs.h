#pragma once
#include <stdbool.h>
#include <stdint.h>
#include "esp_err.h"

void s4_outputs_init(void);
esp_err_t s4_led_set(uint8_t red, uint8_t green, uint8_t blue);
void s4_motor_set(bool on);
