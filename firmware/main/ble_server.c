#include <string.h>

#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "protocol.h"
#include "s4_outputs.h"
#include "peripherals.h"
#include "ble_server.h"
#include "warning_level.h"
#include "esp_log.h"
#include "esp_timer.h"
#include "nvs_flash.h"
#include "nimble/nimble_port.h"
#include "nimble/nimble_port_freertos.h"
#include "host/ble_hs.h"
#include "host/util/util.h"
#include "services/gap/ble_svc_gap.h"
#include "services/gatt/ble_svc_gatt.h"

static const char *TAG = "hipper_ble";
static const char name[] = "Hipper";
static uint16_t connection = BLE_HS_CONN_HANDLE_NONE;
static uint16_t notify_handle;
static bool subscribed;
static uint8_t addr_type;
static struct ble_npl_callout status_timer;
static struct ble_npl_callout motor_timer;
typedef enum { MOTOR_IDLE, MOTOR_ALERT, BEFORE_DISCONNECT, DISCONNECT_FIRST, DISCONNECT_GAP, DISCONNECT_LAST } motor_phase_t;
static motor_phase_t motor_phase;
static bool disconnect_after_alert;
enum { DISCONNECT_PULSE_MS = 100, DISCONNECT_GAP_MS = 150 };
static uint8_t led_color[3] = {32, 32, 32};
typedef enum { IDLE, ACTIVE, MANUAL_OFF } guardian_state_t;
static guardian_state_t state = IDLE;
// Only accessed on the NimBLE host. Keep partial seconds across ACTIVE periods.
static int64_t active_total_us;
static int64_t active_started_us;
static bool manual_off, camera_ready, led_active;
static struct ble_npl_callout motion_timer;
// Even generations enable inference. Odd generations pause it.
static uint32_t generation = 1;
static portMUX_TYPE gate = portMUX_INITIALIZER_UNLOCKED;
static struct ble_npl_event warning_event;
static struct ble_npl_event test_alert_event;
static struct ble_npl_event demo_alert_event;
static hipper_alert_t pending;
static bool has_pending;
static bool notify_pending;
static bool can_notify;

uint32_t guardian_generation(void)
{
    portENTER_CRITICAL(&gate);
    uint32_t value = generation;
    portEXIT_CRITICAL(&gate);
    return value;
}
static bool notify_raw(const uint8_t *data, uint16_t len);
static void output_alert(hipper_alert_t alert, bool deliver);

static void motor_step(motor_phase_t phase, bool on, unsigned duration_ms)
{
    if (ble_npl_callout_reset(&motor_timer, ble_npl_time_ms_to_ticks32(duration_ms)) != 0) {
        ESP_LOGW(TAG, "Motor timer failed");
        phase = MOTOR_IDLE;
        on = false;
    }
    motor_phase = phase;
    s4_motor_set(on);
}

static void advance_motor(struct ble_npl_event *event)
{
    if (motor_phase == MOTOR_ALERT && disconnect_after_alert) {
        disconnect_after_alert = false;
        motor_step(BEFORE_DISCONNECT, false, DISCONNECT_GAP_MS);
    } else if (motor_phase == BEFORE_DISCONNECT) {
        motor_step(DISCONNECT_FIRST, true, DISCONNECT_PULSE_MS);
    } else if (motor_phase == DISCONNECT_FIRST) {
        motor_step(DISCONNECT_GAP, false, DISCONNECT_GAP_MS);
    } else if (motor_phase == DISCONNECT_GAP) {
        motor_step(DISCONNECT_LAST, true, DISCONNECT_PULSE_MS);
    } else {
        motor_phase = MOTOR_IDLE;
        s4_motor_set(false);
    }
}

static void cancel_vibration(void)
{
    ble_npl_callout_stop(&motor_timer);
    motor_phase = MOTOR_IDLE;
    disconnect_after_alert = false;
    s4_motor_set(false);
}
static int on_gap(struct ble_gap_event *event, void *arg);

void guardian_camera_ready(uint32_t frame_generation)
{
    portENTER_CRITICAL(&gate);
    if (generation == frame_generation) camera_ready = true;
    portEXIT_CRITICAL(&gate);
}

// Runs only on the NimBLE host, including when no phone is connected.
static void refresh_state(void)
{
    const guardian_state_t enabled_state = imu_available() && is_walking() ? ACTIVE : IDLE;
    const guardian_state_t next = manual_off ? MANUAL_OFF : enabled_state;
    if (next != state) {
        if (state == ACTIVE) {
            active_total_us += esp_timer_get_time() - active_started_us;
        } else if (next == ACTIVE) {
            active_started_us = esp_timer_get_time();
        }
        portENTER_CRITICAL(&gate);
        if ((next == ACTIVE) != (state == ACTIVE)) generation++;
        has_pending = false;
        camera_ready = false;
        portEXIT_CRITICAL(&gate);
        state = next;
        if (next == MANUAL_OFF || (next == IDLE && motor_phase == MOTOR_ALERT && !disconnect_after_alert))
            cancel_vibration();
        ESP_LOGI(TAG, "guardian %s", next == ACTIVE ? "ACTIVE" :
                 next == IDLE ? "IDLE" : "MANUAL_OFF");
    }
    portENTER_CRITICAL(&gate);
    bool light = camera_ready && state == ACTIVE;
    portEXIT_CRITICAL(&gate);
    if (light != led_active &&
        s4_led_set(light ? led_color[0] : 0, light ? led_color[1] : 0,
                   light ? led_color[2] : 0) == ESP_OK) led_active = light;
}

static void poll_motion(struct ble_npl_event *event)
{
    refresh_state();
    ble_npl_callout_reset(&motion_timer, ble_npl_time_ms_to_ticks32(50));
}

static int access_value(uint16_t conn, uint16_t attr, struct ble_gatt_access_ctxt *ctx, void *arg)
{
    if (ctx->op != BLE_GATT_ACCESS_OP_WRITE_CHR) {
        return BLE_ATT_ERR_READ_NOT_PERMITTED;
    }
    unsigned len = OS_MBUF_PKTLEN(ctx->om);
    if (len == 0 || len > WRITE_SIZE) {
    ESP_LOGW(TAG, "Invalid write length=%u, max=%d",len, WRITE_SIZE);
    return BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;
}
    uint8_t raw[WRITE_SIZE];
    if (os_mbuf_copydata(ctx->om, 0, len, raw) != 0) {
        return BLE_ATT_ERR_UNLIKELY;
    }
    ESP_LOGI(TAG, "Write conn=%u length=%u", conn, len);
    ESP_LOG_BUFFER_HEX_LEVEL(TAG, raw, len, ESP_LOG_INFO);
    if (raw[0] == 0x0C) {
        if (len != 4) return BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;
        if (led_active && state == ACTIVE && s4_led_set(raw[1], raw[2], raw[3]) != ESP_OK)
            return BLE_ATT_ERR_UNLIKELY;
        memcpy(led_color, raw + 1, sizeof(led_color));
    } else if (raw[0] == 0x0A || raw[0] == 0x0B) {
        if (len != 2) return BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;
        if (raw[1] > 1) return BLE_ATT_ERR_VALUE_NOT_ALLOWED;
        /* 0B selects the phone banner. Both modes use the board motor. */
        if (raw[0] == 0x0A) {
            manual_off = raw[1] == 0;
            refresh_state();
        }
    }
    return 0;
}

static const struct ble_gatt_chr_def characteristics[] = {
    { .uuid = &hipper_notify.u, .access_cb = access_value,
      .flags = BLE_GATT_CHR_F_NOTIFY, .val_handle = &notify_handle },
    { .uuid = &hipper_write.u, .access_cb = access_value, .flags = BLE_GATT_CHR_F_WRITE },
    {0}
};
static const struct ble_gatt_svc_def services[] = {
    { .type = BLE_GATT_SVC_TYPE_PRIMARY, .uuid = &hipper_service.u,
      .characteristics = characteristics },
    {0}
};

// Serialize TX and disconnect events on the host queue.
static void schedule_status(void)
{
    int rc = ble_npl_callout_reset(&status_timer, ble_npl_time_ms_to_ticks32(1000));
    if (rc) ESP_LOGE(TAG, "demo timer rc=%d", rc);
}

// AI task publishes risk transitions. Only the NimBLE host drives the motor and TX.
void publish_warning(int object, int level, uint32_t frame_generation)
{
    if (level != WARN_DANGER) return;
    portENTER_CRITICAL(&gate);
    bool current = generation == frame_generation && !(generation & 1);
    if (current) {
        // Fixed protocol placeholder; no measured distance.
        pending = (hipper_alert_t){.object = object, .level = level,
                                   .distance_dm = 10};
        notify_pending = can_notify;
        has_pending = true;
    }
    portEXIT_CRITICAL(&gate);
    if (current) ble_npl_eventq_put(nimble_port_get_dflt_eventq(), &warning_event);
}

static void send_warning(struct ble_npl_event *event)
{
    portENTER_CRITICAL(&gate);
    bool ready = has_pending;
    bool deliver = notify_pending;
    hipper_alert_t alert = pending;
    has_pending = false;
    portEXIT_CRITICAL(&gate);
    if (!ready) return;
    output_alert(alert, deliver);
}

static void vibrate_alert(void)
{
    motor_step(MOTOR_ALERT, true, 500);
}

static void send_test_alert(struct ble_npl_event *event)
{
    if (manual_off) {
        ESP_LOGI(TAG, "test alert blocked (OFF)");
        return;
    }
    ESP_LOGI(TAG, "test alert (ON), notify subscribed=%d", subscribed);
    if (event == &demo_alert_event) {
        if (!subscribed || connection == BLE_HS_CONN_HANDLE_NONE) return;
        static const hipper_alert_t samples[] = {
            {.object = 1, .level = 1, .distance_dm = 25},
            {.object = 2, .level = 2, .distance_dm = 10},
            {.object = 3, .level = 1, .distance_dm = 25},
        };
        static size_t index;
        hipper_alert_t alert = samples[index];
        index = (index + 1) % (sizeof(samples) / sizeof(samples[0]));
        if (alert.level != WARN_DANGER) {
            ESP_LOGI(TAG, "demo CAUTION (log only)");
            return;
        }
        uint8_t payload[ALERT_SIZE];
        encode_alert(alert, payload);
        if (notify_raw(payload, sizeof(payload))) vibrate_alert();
        return;
    }
    output_alert((hipper_alert_t){.object = 1, .distance_dm = 15, .level = WARN_DANGER}, subscribed);
}

void request_test_alert(bool demo)
{
    ble_npl_eventq_put(nimble_port_get_dflt_eventq(), demo ? &demo_alert_event : &test_alert_event);
}

static void output_alert(hipper_alert_t alert, bool deliver)
{
    vibrate_alert();

    if (subscribed && deliver) {
        uint8_t payload[ALERT_SIZE];
        encode_alert(alert, payload);
        notify_raw(payload, sizeof(payload));
    }
}

static void send_status(struct ble_npl_event *event)
{
    if (!subscribed ||
        connection == BLE_HS_CONN_HANDLE_NONE) {
        return;
    }

    // 정상 상태
    const uint8_t status[] = {0x03, !(guardian_generation() & 1) ? 0x01 : 0x02};
    notify_raw(status, sizeof(status));

    // 생존 신호
    const uint8_t heartbeat[] = {0x04};
    notify_raw(heartbeat, sizeof(heartbeat));

    int64_t active_us = active_total_us;
    if (state == ACTIVE) {
        active_us += esp_timer_get_time() - active_started_us;
    }
    uint8_t usage[ACTIVE_USAGE_SIZE];
    encode_active_usage((uint32_t)(active_us / 1000000), usage);
    notify_raw(usage, sizeof(usage));

    schedule_status();
}
static bool notify_raw(const uint8_t *data, uint16_t len)
{
    if (connection == BLE_HS_CONN_HANDLE_NONE ||
        !subscribed) {
        return false;
    }

    struct os_mbuf *om = ble_hs_mbuf_from_flat(data, len);

    if (om == NULL) {
        return false;
    }

    int rc = ble_gatts_notify_custom(
        connection, notify_handle, om);

    if (rc == 0) {
        ESP_LOGI(TAG, "Notify queued");
        ESP_LOG_BUFFER_HEX_LEVEL(
            TAG, data, len, ESP_LOG_INFO);
    } else {
        ESP_LOGW(TAG, "Notify rc=%d", rc);
    }
    return rc == 0;
}

static void clear_connection(void)
{
    portENTER_CRITICAL(&gate);
    can_notify = notify_pending = false;
    portEXIT_CRITICAL(&gate);
    subscribed = false;
    connection = BLE_HS_CONN_HANDLE_NONE;
    ble_npl_callout_stop(&status_timer);
}

// Advertising payload: device name and 128-bit service UUID.
static void advertise(void)
{
    ble_uuid128_t uuid = hipper_service;
    struct ble_hs_adv_fields fields = {
        .flags = BLE_HS_ADV_F_DISC_GEN | BLE_HS_ADV_F_BREDR_UNSUP,
        .name = (const uint8_t *)name, .name_len = sizeof(name)-1, .name_is_complete = 1,
        .uuids128 = &uuid, .num_uuids128 = 1, .uuids128_is_complete = 1,
    };
    struct ble_gap_adv_params params = {
        .conn_mode = BLE_GAP_CONN_MODE_UND, .disc_mode = BLE_GAP_DISC_MODE_GEN,
    };
    int rc = ble_gap_adv_set_fields(&fields);
    if (!rc) rc = ble_gap_adv_start(addr_type, NULL, BLE_HS_FOREVER, &params, on_gap, NULL);
    if (rc) ESP_LOGE(TAG, "Advertising rc=%d", rc);
    else ESP_LOGI(TAG, "Advertising %s", name);
}

// Reset CCCD subscription on disconnect.
static int on_gap(struct ble_gap_event *event, void *arg)
{
    switch (event->type) {
    case BLE_GAP_EVENT_CONNECT:
        if (event->connect.status) {
            ESP_LOGW(TAG, "Connect failed status=%d", event->connect.status);
            advertise();
        } else {
            connection = event->connect.conn_handle;
            ESP_LOGI(TAG, "Connected handle=%u", connection);
        }
        break;
    case BLE_GAP_EVENT_SUBSCRIBE:
        if (event->subscribe.conn_handle == connection && event->subscribe.attr_handle == notify_handle) {
            subscribed = event->subscribe.cur_notify;
            portENTER_CRITICAL(&gate);
            can_notify = subscribed;
            if (!subscribed) notify_pending = false;
            portEXIT_CRITICAL(&gate);
            ESP_LOGI(TAG, "Notify subscribed=%d", subscribed);
            if (subscribed) {
                schedule_status();
            } else {
                ble_npl_callout_stop(&status_timer);
            }
        }
        break;
    case BLE_GAP_EVENT_DISCONNECT:
        if (event->disconnect.conn.conn_handle != connection) break;
        ESP_LOGI(TAG, "Disconnected reason=%d", event->disconnect.reason);
        clear_connection();
        if (!manual_off) {
            ESP_LOGI(TAG, "Disconnect vibration: two short pulses");
            if (motor_phase == MOTOR_ALERT) disconnect_after_alert = true;
            else motor_step(DISCONNECT_FIRST, true, DISCONNECT_PULSE_MS);
        }
        advertise();
        break;
    case BLE_GAP_EVENT_ADV_COMPLETE:
        if (connection == BLE_HS_CONN_HANDLE_NONE) advertise();
        break;
    }
    return 0;
}

static void on_sync(void)
{
    ESP_ERROR_CHECK(ble_hs_util_ensure_addr(0));
    ESP_ERROR_CHECK(ble_hs_id_infer_auto(0, &addr_type));
    advertise();
}

static void on_reset(int reason)
{
    ESP_LOGW(TAG, "Host reset reason=%d", reason);
    cancel_vibration();
    clear_connection();
}

static void host_task(void *arg)
{
    nimble_port_run();
    nimble_port_freertos_deinit();
}

void start_ble(void)
{
    s4_outputs_init();
    ESP_ERROR_CHECK(nvs_flash_init());
    ESP_ERROR_CHECK(nimble_port_init());
    ble_svc_gap_init();
    ble_svc_gatt_init();
    ESP_ERROR_CHECK(ble_svc_gap_device_name_set(name));
    ESP_ERROR_CHECK(ble_gatts_count_cfg(services));
    ESP_ERROR_CHECK(ble_gatts_add_svcs(services));
    ble_hs_cfg.sync_cb = on_sync;
    ble_hs_cfg.reset_cb = on_reset;
    ESP_ERROR_CHECK(ble_npl_callout_init(&status_timer, nimble_port_get_dflt_eventq(), send_status, NULL));
    ESP_ERROR_CHECK(ble_npl_callout_init(&motor_timer, nimble_port_get_dflt_eventq(), advance_motor, NULL));
    ble_npl_event_init(&warning_event, send_warning, NULL);
    ble_npl_event_init(&test_alert_event, send_test_alert, NULL);
    ble_npl_event_init(&demo_alert_event, send_test_alert, NULL);
    ESP_ERROR_CHECK(ble_npl_callout_init(&motion_timer, nimble_port_get_dflt_eventq(), poll_motion, NULL));
    ESP_ERROR_CHECK(ble_npl_callout_reset(&motion_timer, ble_npl_time_ms_to_ticks32(50)));
    nimble_port_freertos_init(host_task);
}
