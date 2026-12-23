#pragma once
#include <stdbool.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
void start_ble(void);
void request_test_alert(bool demo);
void guardian_camera_ready(uint32_t frame_generation);
uint32_t guardian_generation(void);
void publish_warning(int object, int level, uint32_t frame_generation);
#ifdef __cplusplus
}
#endif
