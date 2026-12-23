
// UUID 및 경고 데이터 인코딩
#include "protocol.h"

// Nordic UART Service UUID (Little Endian)
#define NUS_UUID(id) BLE_UUID128_INIT( \
    0x9e, 0xca, 0xdc, 0x24, \
    0x0e, 0xe5, 0xa9, 0xe0, \
    0x93, 0xf3, 0xa3, 0xb5, \
    id, 0x00, 0x40, 0x6e)

// 앱 담당자와 합의한 UUID
const ble_uuid128_t hipper_service = NUS_UUID(1);
const ble_uuid128_t hipper_notify  = NUS_UUID(3);
const ble_uuid128_t hipper_write   = NUS_UUID(2);

// 경고 데이터 4바이트 인코딩
void encode_alert(hipper_alert_t alert,
                  uint8_t out[ALERT_SIZE])
{
    out[0] = 0x01;              // 메시지 종류: 경고
    out[1] = alert.object;       // 물체
    out[2] = alert.distance_dm;  // 거리 (0.1m 단위)
    out[3] = alert.level;        // 위험도
}

void encode_active_usage(uint32_t seconds, uint8_t out[ACTIVE_USAGE_SIZE])
{
    out[0] = 0x05;
    for (unsigned i = 0; i < sizeof(seconds); ++i) {
        out[1 + i] = (uint8_t)(seconds >> (8 * i));
    }
}
