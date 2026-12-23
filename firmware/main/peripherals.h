
#pragma once
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif
bool imu_available(void);  // A valid sample arrived within the last 500 ms.
bool is_walking(void);      // Latest R7 walking state.
#ifdef __cplusplus
}

void start_imu();
void camera_indicator(bool active);
void log_warning_motion();
#endif
