#pragma once

#include <cstddef>
#include <cstdint>

void start_wifi_live();
bool wifi_live_frame_requested();
// Takes ownership of the JPEG allocated by the camera encoder.
void wifi_live_publish(uint8_t *jpeg, size_t length);
