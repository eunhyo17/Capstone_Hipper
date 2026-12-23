#pragma once
#include <stdint.h>
#include "host/ble_uuid.h"

/* 앱과 합의한 UUID와 경고 형식 */
extern const ble_uuid128_t hipper_service, hipper_notify, hipper_write;
enum { ALERT_SIZE = 4, ACTIVE_USAGE_SIZE = 5, WRITE_SIZE = 20 };
typedef struct {
    uint8_t object;
    uint8_t level;
    uint8_t distance_dm;
} hipper_alert_t;
void encode_alert(hipper_alert_t alert, uint8_t out[ALERT_SIZE]);
void encode_active_usage(uint32_t seconds, uint8_t out[ACTIVE_USAGE_SIZE]);
