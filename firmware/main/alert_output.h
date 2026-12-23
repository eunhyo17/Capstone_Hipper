// DANGER: 150 ms on/off. SAFE and CAUTION: off.
#pragma once
#include "warning.h"

// GPIO -1 disables that output.
// *_on_level: 켤 때 내보낼 신호 (XIAO LED는 0, AO3400A 같은 N채널 MOSFET은 1).
void alert_output_init(int led_gpio, int led_on_level, int motor_gpio, int motor_on_level);

void alert_output_set(warn_level_t level);
