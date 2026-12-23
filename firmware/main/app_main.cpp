// QVGA RGB565 -> RGB 288x224 -> ESPDet -> QVGA bounding boxes.
#include "dl_detect_espdet_postprocessor.hpp"
#include "dl_image_preprocessor.hpp"
#include "dl_model_base.hpp"
#include "driver/gpio.h"
#include "driver/pulse_cnt.h"
#include "driver/temperature_sensor.h"
#include "driver/usb_serial_jtag.h"
#include "driver/usb_serial_jtag_vfs.h"
#include "esp_camera.h"
#include "img_converters.h"
#include "esp_heap_caps.h"
#include "esp_log.h"
#include "esp_timer.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "alert_output.h"
#include "peripherals.h"
#include "ble_server.h"
#include "camera_tune.h"
#include "stabilizer.h"
#include "warning.h"
#include "xiao_esp32s3_sense_pins.h"
#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <list>
#include <unistd.h>

static const char *TAG = "hipper";

static constexpr float CLASS_CONF[] = {0.35f, 0.30f, 0.20f}; // final_D conf_f1: person, pole, obstacle
static constexpr float SCORE_THR = CLASS_CONF[2]; // lowest accepted class score
// Stabilizer: steady "object present" state made from the flickering per-frame boxes.
static const int STABLE_WINDOW = 5;   // look at the last 5 frames
static const int STABLE_ON_COUNT = 2; // ON when detected in at least 2 of them
static const int STABLE_HOLD = 7;     // OFF after 7 frames (about 1 s) without a detection
// true: EVENT/WATCH pictures follow the stabilized state. false: they follow the raw boxes (every flicker).
static const bool EVENT_ON_STABLE = true;
static const float NMS_THR = 0.70f;
static const int TOP_K = 10;       // max boxes per frame
// CAM_PRESETS index; 0 = sensor defaults.

static const int CAM_PRESET = 0;
static const int TUNE_SETTLE = 10;  // TUNE mode: frames to wait after changing the settings
static const int TUNE_MEASURE = 25; // TUNE mode: frames measured per preset
static const bool CAM_VFLIP = false;   // set true if the picture is upside down
static const bool CAM_HMIRROR = true;  // Mirror at the sensor before inference.
static const char *CLASS_NAMES[] = {"person", "pole", "obstacle"};


static int AUTO_SNAPSHOT_EVERY = 0;
// Chip temperature guard (degrees C, internal sensor of the ESP32-S3).
static const float TEMP_WARN_C = 70;   // warning threshold
static const float TEMP_STOP_C = 80;   // suspension threshold
static const float TEMP_RESUME_C = 65; // resume threshold
static const gpio_num_t LED_PIN = GPIO_NUM_21; // XIAO user LED, lights when the pin is LOW. Shows the warning.
// BOOT cycles picture modes.
static const gpio_num_t BOOT_BTN = GPIO_NUM_0;


// Symbol generated from main/models/hipper_s3_224x288_final_D.espdl
extern const uint8_t model_espdl[] asm("_binary_hipper_s3_224x288_final_D_espdl_start");

// Per-class peak scores before thresholding.

static void filter_scores_and_get_peaks(dl::Model *model, float best[3])
{
    static const char *names[] = {"score0", "score1", "score2"};
    float logits[3] = {-INFINITY, -INFINITY, -INFINITY};
    for (const char *name : names) {
        dl::TensorBase *t = model->get_output(name);
        auto *scores = static_cast<int8_t *>(t->data);
        int cutoff[3];
        for (int c = 0; c < 3; ++c) {
            float p = CLASS_CONF[c];
            cutoff[c] = static_cast<int>(ceilf(ldexpf(logf(p / (1.f - p)), -t->exponent)));
        }
        int8_t peak[3] = {-128, -128, -128};
        for (int i = 0; i < t->get_size(); ++i) {
            if (scores[i] > peak[i % 3]) peak[i % 3] = scores[i];
            // Filter the output logits before ESPDet selects overlapping boxes and top K.
            if (scores[i] < cutoff[i % 3]) scores[i] = INT8_MIN;
        }
        for (int c = 0; c < 3; ++c) {
            logits[c] = fmaxf(logits[c], ldexpf(peak[c], t->exponent));
        }
    }
    for (int c = 0; c < 3; ++c) best[c] = 1.f / (1.f + expf(-logits[c]));
}

static int input_value(const dl::TensorBase *input, int i)
{
    if (input->dtype == dl::DATA_TYPE_INT16) return static_cast<const int16_t *>(input->data)[i];
    return static_cast<const int8_t *>(input->data)[i];
}

static void input_means(dl::TensorBase *input, int mean[3])
{
    const int count = input->get_size() / 3;
    int64_t sum[3] = {};
    int n = 0;
    for (int i = 0; i < count; i += 16, ++n) {
        for (int c = 0; c < 3; ++c) sum[c] += input_value(input, i * 3 + c);
    }
    const float scale = ldexpf(255.f, input->exponent) / n;
    for (int c = 0; c < 3; ++c) mean[c] = static_cast<int>(sum[c] * scale);
}

// Convert the saved tensor in place only when this picture will be sent.
template <typename T>
static void snapshot_bgr(uint8_t *img, int len, float scale)
{
    const T *src = reinterpret_cast<const T *>(img);
    for (int i = 0; i < len; i += 3) {
        const int r = src[i] * scale, g = src[i + 1] * scale, b = src[i + 2] * scale;
        img[i] = std::clamp(b, 0, 255);
        img[i + 1] = std::clamp(g, 0, 255);
        img[i + 2] = std::clamp(r, 0, 255);
    }
}

static void send_snapshot(uint8_t *img, dl::TensorBase *input, std::list<dl::detect::result_t> &results, int cam_w, int cam_h,
                          const char *tag, bool wifi_snapshot)
{
    int w = input->shape[2], h = input->shape[1];
    int len = w * h * 3;
    float scale = ldexpf(255.f, input->exponent);
    if (input->dtype == dl::DATA_TYPE_INT16) snapshot_bgr<int16_t>(img, len, scale);
    else snapshot_bgr<int8_t>(img, len, scale);
    // Boxes: person red, pole green, obstacle blue (B, G, R)
    static const uint8_t colors[3][3] = {{0, 0, 255}, {0, 255, 0}, {255, 128, 0}};
    for (const auto &r : results) {
        const uint8_t *c = colors[(r.category >= 0 && r.category < 3) ? r.category : 0];
        int x1 = r.box[0] * w / cam_w, y1 = r.box[1] * h / cam_h;
        int x2 = r.box[2] * w / cam_w, y2 = r.box[3] * h / cam_h;
        if (x1 < 0) x1 = 0;
        if (y1 < 0) y1 = 0;
        if (x2 > w - 1) x2 = w - 1;
        if (y2 > h - 1) y2 = h - 1;
        for (int x = x1; x <= x2; x++) {
            memcpy(img + (y1 * w + x) * 3, c, 3);
            memcpy(img + (y2 * w + x) * 3, c, 3);
        }
        for (int y = y1; y <= y2; y++) {
            memcpy(img + (y * w + x1) * 3, c, 3);
            memcpy(img + (y * w + x2) * 3, c, 3);
        }
    }

    // Draw the person detection corridor in yellow for calibration.
    static const uint8_t yellow[3] = {0, 255, 255};
    for (int y = 0; y < h; y++) {
        int cam_y = y * cam_h / h;
        if (cam_y < warncfg::PATH_TOP_Y - 20) {
            continue;
        }
        int half = warn_path_half_width(cam_y, true);
        int xl = (warncfg::PATH_CENTER_X - half) * w / cam_w, xr = (warncfg::PATH_CENTER_X + half) * w / cam_w;
        if (xl >= 0 && xl < w) memcpy(img + (y * w + xl) * 3, yellow, 3);
        if (xr >= 0 && xr < w) memcpy(img + (y * w + xr) * 3, yellow, 3);
    }

    uint8_t *jpg = nullptr;
    size_t jpg_len = 0;
    if (!fmt2jpg(img, len, w, h, PIXFORMAT_RGB888, 80, &jpg, &jpg_len)) {
        printf("IMG_ERROR jpeg encoding failed\n");
        return;
    }

    if (tag) {
        static const char tbl[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        printf("\nIMG_BEGIN %d %d %d %d %d %s\n", w, h, cam_w, cam_h, (int)jpg_len, tag);
        for (const auto &r : results) {
            printf("IMG_BOX %d %.2f %d %d %d %d\n", r.category, r.score, r.box[0], r.box[1], r.box[2], r.box[3]);
        }
        char line[1024 + 2];
        int n = 0;
        for (size_t i = 0; i < jpg_len; i += 3) {
            size_t left = jpg_len - i;
            uint32_t v = jpg[i] << 16;
            if (left > 1) v |= jpg[i + 1] << 8;
            if (left > 2) v |= jpg[i + 2];
            line[n++] = tbl[(v >> 18) & 63];
            line[n++] = tbl[(v >> 12) & 63];
            line[n++] = left > 1 ? tbl[(v >> 6) & 63] : '=';
            line[n++] = left > 2 ? tbl[v & 63] : '=';
            if (n >= 1024) {
                line[n] = 0;
                puts(line);
                n = 0;
            }
        }
        if (n) {
            line[n] = 0;
            puts(line);
        }
        printf("IMG_END\n");
        fflush(stdout);
    }
    free(jpg);
}

// Picture modes. The BOOT button steps OFF -> EVENT -> WATCH -> STREAM -> TUNE -> OFF.
//   OFF    : no pictures (clean log, use this to measure speed)
//   EVENT  : one picture when boxes appear (0 box -> box) and one when they are gone (box -> 0 box)
//   WATCH  : EVENT + a preview picture every PREVIEW_EVERY frames (record while watching)
//   STREAM : a picture every frame (live view, slow)
//   TUNE   : steps through the camera presets, one picture per preset (camera tuning)
enum pic_mode_t { MODE_OFF = 0, MODE_EVENT, MODE_WATCH, MODE_STREAM, MODE_TUNE, MODE_COUNT };
static const char *MODE_NAMES[] = {"OFF", "EVENT", "WATCH", "STREAM", "TUNE"};
static int PREVIEW_EVERY = 10; // WATCH mode: one preview per this many frames (about every 1.5 s)

// Last command letter sent by the PC, or 0. s = one picture, e = EVENT, w = WATCH, v = STREAM, t = TUNE, o = OFF.
static std::atomic<char> camera_command{0};
// Opt-in USB trial. Normal inference runs uncapped after boot.
static constexpr int64_t BENCH_FRAME_PERIOD_US = 250000;
static std::atomic<bool> bench_pacing{false};

static void console_task(void *)
{
    usb_serial_jtag_driver_config_t config = USB_SERIAL_JTAG_DRIVER_CONFIG_DEFAULT();
    ESP_ERROR_CHECK(usb_serial_jtag_driver_install(&config));
    usb_serial_jtag_vfs_use_driver();
    ESP_LOGI(TAG, "USB console ready: 1/a test alerts, 4 pace inference at 4 fps, 0 restore normal");
    while (true) {
        char ch;
        if (read(STDIN_FILENO, &ch, 1) == 1) {
            if (ch == '1' || ch == 'a') request_test_alert(ch == '1');
            if (ch == '4' || ch == '0') {
                bench_pacing.store(ch == '4');
                ESP_LOGI(TAG, "Inference benchmark: %s", ch == '4' ? "4 fps cap" : "normal");
            }
            if (ch == 's' || ch == 'e' || ch == 'w' || ch == 'v' || ch == 't' || ch == 'o') {
                camera_command.store(ch);
            }
        }
        else vTaskDelay(pdMS_TO_TICKS(50));
    }
}

static void camera_standby(sensor_t *sensor)
{
    // Set the sensor's SCCB standby bit before deinit releases SCCB and XCLK.
    int reg, mask;
    switch (sensor->id.PID) {
    case OV2640_PID:
        reg = 0x109;  // Sensor bank COM2.
        mask = 0x10;
        break;
    case OV3660_PID:
    case OV5640_PID:
        reg = 0x3008; // System control, software power down.
        mask = 0x40;
        break;
    default:
        ESP_LOGW(TAG, "sensor 0x%04x has no configured standby register", sensor->id.PID);
        return;
    }
    if (sensor->set_reg(sensor, reg, mask, mask) == 0 &&
        sensor->get_reg(sensor, reg, mask) == mask) {
        ESP_LOGI(TAG, "camera standby set (PID 0x%04x)", sensor->id.PID);
    } else {
        ESP_LOGW(TAG, "camera standby could not be confirmed (PID 0x%04x)", sensor->id.PID);
    }
}

static esp_err_t camera_init()
{
    camera_config_t c = {};
    c.pin_pwdn = CAM_PIN_PWDN;
    c.pin_reset = CAM_PIN_RESET;
    c.pin_xclk = CAM_PIN_XCLK;
    c.pin_sccb_sda = CAM_PIN_SIOD;
    c.pin_sccb_scl = CAM_PIN_SIOC;
    c.pin_d7 = CAM_PIN_D7;
    c.pin_d6 = CAM_PIN_D6;
    c.pin_d5 = CAM_PIN_D5;
    c.pin_d4 = CAM_PIN_D4;
    c.pin_d3 = CAM_PIN_D3;
    c.pin_d2 = CAM_PIN_D2;
    c.pin_d1 = CAM_PIN_D1;
    c.pin_d0 = CAM_PIN_D0;
    c.pin_vsync = CAM_PIN_VSYNC;
    c.pin_href = CAM_PIN_HREF;
    c.pin_pclk = CAM_PIN_PCLK;
    c.xclk_freq_hz = 20000000;
    c.ledc_timer = LEDC_TIMER_0;
    c.ledc_channel = LEDC_CHANNEL_0;
    c.pixel_format = PIXFORMAT_RGB565;
    c.frame_size = FRAMESIZE_QVGA; // 320x240
    c.jpeg_quality = 12;           // unused for RGB565
    c.fb_count = 2;
    c.fb_location = CAMERA_FB_IN_PSRAM;
    c.grab_mode = CAMERA_GRAB_LATEST; // always the newest frame

    esp_err_t err = esp_camera_init(&c);
    if (err != ESP_OK) {
        return err;
    }
    sensor_t *s = esp_camera_sensor_get();
    ESP_LOGI(TAG, "camera sensor PID: 0x%04x (0x26 = OV2640, 0x3660 = OV3660, 0x5640 = OV5640)", s->id.PID);
    s->set_vflip(s, CAM_VFLIP ? 1 : 0);
    if (s->set_hmirror(s, CAM_HMIRROR ? 1 : 0) != 0) {
        camera_standby(s);
        esp_camera_deinit();
        return ESP_FAIL;
    }
    return ESP_OK;
}

static temperature_sensor_handle_t temp_init()
{
    temperature_sensor_handle_t h = nullptr;
    temperature_sensor_config_t cfg = TEMPERATURE_SENSOR_CONFIG_DEFAULT(20, 100);
    if (temperature_sensor_install(&cfg, &h) != ESP_OK || temperature_sensor_enable(h) != ESP_OK) {
        ESP_LOGW(TAG, "chip temperature sensor not available");
        return nullptr;
    }
    return h;
}

// Count the sensor's physical VSYNC edges, including frames replaced in the camera queue.
static pcnt_unit_handle_t init_frame_counter()
{
    pcnt_unit_config_t cfg = {};
    cfg.low_limit = -32768;
    cfg.high_limit = 32767;
    pcnt_unit_handle_t unit = nullptr;
    if (pcnt_new_unit(&cfg, &unit) != ESP_OK) return nullptr;
    pcnt_chan_config_t pins = {};
    pins.edge_gpio_num = CAM_PIN_VSYNC;
    pins.level_gpio_num = -1;
    pcnt_channel_handle_t channel = nullptr;
    if (pcnt_new_channel(unit, &pins, &channel) == ESP_OK &&
        pcnt_channel_set_edge_action(channel, PCNT_CHANNEL_EDGE_ACTION_INCREASE,
                                     PCNT_CHANNEL_EDGE_ACTION_HOLD) == ESP_OK &&
        pcnt_unit_enable(unit) == ESP_OK) return unit;
    if (channel) pcnt_del_channel(channel);
    pcnt_del_unit(unit);
    return nullptr;
}

static void print_warning_change(const warn_result_t &w)
{
    if (w.has_object) {
        const char *name = (w.object.category >= 0 && w.object.category < 3) ? CLASS_NAMES[w.object.category] : "?";
        printf("[DETECTION] class=%s confidence=%.2f box=(%d,%d)-(%d,%d) w=%d h=%d\n",
               name,
               w.object.score,
               w.object.x1,
               w.object.y1,
               w.object.x2,
               w.object.y2,
               w.object.x2 - w.object.x1 + 1,
               w.object.y2 - w.object.y1 + 1);
        printf("[PATH] in_path=%s (objects in path: %d)\n", w.in_path ? "true" : "false", w.n_in_path);
    } else {
        printf("[DETECTION] none\n");
    }
    printf("[RISK] level=%s (this frame alone: %s)\n", warn_level_name(w.level), warn_level_name(w.raw_level));
}

extern "C" void app_main(void)
{
    // Probe the IMU before starting the camera or BLE.
    start_imu();
    vTaskDelay(pdMS_TO_TICKS(2000)); // time to open the serial monitor
    alert_output_init(LED_PIN, 0, -1, 0);
    start_ble();
    ESP_ERROR_CHECK(xTaskCreate(console_task, "console", 3072, nullptr, 2, nullptr) == pdPASS
                        ? ESP_OK : ESP_ERR_NO_MEM);
    // Put the camera sensor in standby before the first active frame.
    if ((guardian_generation() & 1) && camera_init() == ESP_OK) {
        camera_standby(esp_camera_sensor_get());
        ESP_ERROR_CHECK_WITHOUT_ABORT(esp_camera_deinit());
    }
    while (guardian_generation() & 1) vTaskDelay(pdMS_TO_TICKS(50));

    dl::Model *model = new dl::Model((const char *)model_espdl, fbs::MODEL_LOCATION_IN_FLASH_RODATA);
    dl::TensorBase *input = model->is_built() ? model->get_input() : nullptr;
    bool valid = input && input->data && input->shape == std::vector<int>({1, 224, 288, 3}) &&
                 (input->dtype == dl::DATA_TYPE_INT8 || input->dtype == dl::DATA_TYPE_INT16);
    for (int stage = 0; valid && stage < 3; ++stage) {
        const int stride = 8 << stage;
        for (const char *head : {"score", "box"}) {
            auto *t = model->get_output(std::string(head) + std::to_string(stage));
            const int channels = head[0] == 's' ? 3 : 4;
            if (!t || !t->data || t->dtype != dl::DATA_TYPE_INT8 ||
                t->shape != std::vector<int>({1, 224 / stride, 288 / stride, channels})) {
                valid = false;
                break;
            }
        }
    }
    if (!valid) {
        ESP_LOGE(TAG, "AI disabled: model build failed or ESPDet input/output mismatch");
        delete model;
        return; // BLE, IMU and console run in independent tasks.
    }
    while (guardian_generation() & 1) vTaskDelay(pdMS_TO_TICKS(50));
    if (model->test() == ESP_OK) {
        ESP_LOGI(TAG, "[test] PASS: on-board outputs match the PC outputs stored in the model");
    } else {
        ESP_LOGE(TAG, "[test] FAIL: on-board outputs differ from the PC outputs");
    }

    // RGB normalization: /255; resize without padding.
    dl::image::ImagePreprocessor *pre = new dl::image::ImagePreprocessor(model, {0, 0, 0}, {255, 255, 255});

    // ESPDet strides: 8, 16, 32.
    dl::detect::ESPDetPostProcessor *post = new dl::detect::ESPDetPostProcessor(
        model, pre, SCORE_THR, NMS_THR, TOP_K, {{8, 8, 4, 4}, {16, 16, 8, 8}, {32, 32, 16, 16}});

    Warning warning;
    temperature_sensor_handle_t temp = temp_init();
    sensor_t *sensor = nullptr;
    bool cooling = false;
    CamTuner tuner;
    int tune_idx = 0, tune_count = 0;
    gpio_set_direction(BOOT_BTN, GPIO_MODE_INPUT);
    gpio_set_pull_mode(BOOT_BTN, GPIO_PULLUP_ONLY);
    pic_mode_t mode = MODE_OFF;
    int btn_prev = 1;
    bool had_box = false;
    Stabilizer stab(STABLE_WINDOW, STABLE_ON_COUNT, STABLE_HOLD);
    int stable_prev = 0;

    ESP_LOGI(TAG,
             "start. internal free %u KB, PSRAM free %u KB",
             (unsigned)(heap_caps_get_free_size(MALLOC_CAP_INTERNAL) / 1024),
             (unsigned)(heap_caps_get_free_size(MALLOC_CAP_SPIRAM) / 1024));

    // Save tensor data before inference reuses its buffer.
    uint8_t *snap = (uint8_t *)heap_caps_malloc(input->get_bytes(), MALLOC_CAP_SPIRAM);
    if (!snap) ESP_LOGW(TAG, "snapshot buffer unavailable");
    pcnt_unit_handle_t arrivals = init_frame_counter();
    if (!arrivals) ESP_LOGW(TAG, "camera VSYNC counter unavailable");
    int64_t last = esp_timer_get_time();
    int64_t sample_start = last, inference_us = 0, service_us = 0;
    int64_t max_service_us = 0;
    int64_t next_bench_frame_us = 0;
    bool pacing = false;
    unsigned measured_frames = 0;
    uint32_t frame = 0;
    bool warning_sent = false;
    uint32_t previous_generation = guardian_generation();
    while (true) {
        uint32_t frame_generation = guardian_generation();
        if (frame_generation != previous_generation) {
            // This task owns the driver. Every acquired frame has been returned here.
            if (sensor) {
                if (arrivals) pcnt_unit_stop(arrivals);
                camera_standby(sensor);
                ESP_ERROR_CHECK_WITHOUT_ABORT(esp_camera_deinit());
                sensor = nullptr;
            }
            warning = Warning{};
            stab = Stabilizer(STABLE_WINDOW, STABLE_ON_COUNT, STABLE_HOLD);
            stable_prev = 0;
            had_box = false;
            warning_sent = false;
            alert_output_set(WARN_SAFE);
            previous_generation = frame_generation;
        }
        if (frame_generation & 1) {
            vTaskDelay(pdMS_TO_TICKS(50));
            continue;
        }
        if (cooling) {
            float chip_temp;
            if (temperature_sensor_get_celsius(temp, &chip_temp) != ESP_OK || chip_temp >= TEMP_RESUME_C) {
                vTaskDelay(pdMS_TO_TICKS(100));
                continue;
            }
            cooling = false;
            sample_start = last = esp_timer_get_time();
            measured_frames = 0;
            service_us = inference_us = 0;
            max_service_us = next_bench_frame_us = 0;
            if (arrivals) pcnt_unit_clear_count(arrivals);
        }
        if (!sensor) {
            esp_err_t err = camera_init();
            if (err != ESP_OK) {
                ESP_LOGE(TAG, "camera init failed: %s; retry in 1s", esp_err_to_name(err));
                vTaskDelay(pdMS_TO_TICKS(1000));
                continue;
            }
            sensor = esp_camera_sensor_get();
            tuner.save_defaults(sensor);
            tune_idx = tune_count = 0;
            tuner.apply(sensor, mode == MODE_TUNE ? tune_idx : CAM_PRESET);
            guardian_camera_ready(frame_generation);
            ESP_LOGI(TAG, "camera capture ready");
            if (arrivals) {
                pcnt_unit_clear_count(arrivals);
                pcnt_unit_start(arrivals);
            }
            measured_frames = 0;
            service_us = inference_us = 0;
            max_service_us = next_bench_frame_us = 0;
            sample_start = last = esp_timer_get_time();
            continue;
        }
        const int64_t now_us = esp_timer_get_time();
        const bool requested_pacing = bench_pacing.load();
        if (pacing != requested_pacing) {
            pacing = requested_pacing;
            sample_start = last = now_us;
            measured_frames = 0;
            service_us = inference_us = 0;
            max_service_us = next_bench_frame_us = 0;
            if (arrivals) pcnt_unit_clear_count(arrivals);
        }
        if (pacing && now_us < next_bench_frame_us) {
            const int64_t remaining_us = next_bench_frame_us - now_us;
            const TickType_t ticks = (remaining_us * configTICK_RATE_HZ + 999999) / 1000000;
            vTaskDelay(ticks);
            continue; // Check guardian state again before acquiring another frame.
        }
        camera_fb_t *fb = esp_camera_fb_get();
        if (!fb) {
            alert_output_set(WARN_SAFE);
            warning = Warning{};
            warning_sent = false;
            ESP_LOGW(TAG, "no frame from camera");
            vTaskDelay(pdMS_TO_TICKS(100));
            continue;
        }

        dl::image::img_t img = {};
        img.data = fb->buf;
        img.width = (uint16_t)fb->width;
        img.height = (uint16_t)fb->height;
        img.pix_type = dl::image::DL_IMAGE_PIX_TYPE_RGB565BE; // esp32-camera gives big-endian RGB565

        int64_t t0 = esp_timer_get_time();
        if (pacing) next_bench_frame_us = t0 + BENCH_FRAME_PERIOD_US;
        pre->preprocess(img);
        int64_t t1 = esp_timer_get_time();

        // Diagnostics on the fresh model input (must happen before model->run()).
        int mean[3];
        input_means(input, mean);
        char cmd = camera_command.exchange(0);
        pic_mode_t old_mode = mode;
        if (cmd == 'e') mode = MODE_EVENT;
        if (cmd == 'w') mode = MODE_WATCH;
        if (cmd == 'v') mode = MODE_STREAM;
        if (cmd == 't') mode = MODE_TUNE;
        if (cmd == 'o') mode = MODE_OFF;
        int btn = gpio_get_level(BOOT_BTN);
        if (btn_prev == 1 && btn == 0) {
            mode = (pic_mode_t)((mode + 1) % MODE_COUNT);
        }
        btn_prev = btn;
        if (mode != old_mode) {
            printf("MODE %s\n", MODE_NAMES[mode]);
            if (mode == MODE_TUNE) { // start the sweep at preset 0
                tune_idx = 0;
                tune_count = 0;
                tuner.apply(sensor, tune_idx);
                printf("TUNE %d %d %d %s\n", tune_idx, CAM_PRESET_COUNT, TUNE_SETTLE, CAM_PRESETS[tune_idx].name);
            } else if (old_mode == MODE_TUNE) { // back to the normal preset
                tuner.apply(sensor, CAM_PRESET);
            }
        }
        bool auto_now = AUTO_SNAPSHOT_EVERY > 0 && frame % AUTO_SNAPSHOT_EVERY == 0;
        // Keep a copy of the input whenever a picture might be needed for this frame.
        bool tune_due = mode == MODE_TUNE && tune_count + 1 >= TUNE_SETTLE + TUNE_MEASURE;
        bool wifi_snapshot = false;
        bool want_snapshot = snap && (cmd == 's' || mode == MODE_EVENT || mode == MODE_WATCH ||
                                      mode == MODE_STREAM || tune_due || auto_now || wifi_snapshot);
        if (want_snapshot) {
            memcpy(snap, input->data, input->get_bytes());
        }

        int cam_w = fb->width, cam_h = fb->height;
        esp_camera_fb_return(fb);
        if (guardian_generation() != frame_generation) continue;
        int64_t t1b = esp_timer_get_time();
        model->run(dl::RUNTIME_MODE_MULTI_CORE);
        int64_t t2 = esp_timer_get_time();
        float best[3];
        filter_scores_and_get_peaks(model, best);
        post->clear_result();
        post->postprocess();
        std::list<dl::detect::result_t> &results = post->get_result(img.width, img.height);
        int64_t t3 = esp_timer_get_time();

        if (guardian_generation() != frame_generation) continue;

        int64_t now = esp_timer_get_time();
        float fps = 1e6f / (float)(now - last);
        last = now;
        float celsius = 0;
        if (temp) {
            temperature_sensor_get_celsius(temp, &celsius);
        }

        bool detected[Stabilizer::CLASSES] = {false, false, false};
        for (const auto &r : results) {
            if (r.category >= 0 && r.category < Stabilizer::CLASSES) {
                detected[r.category] = true;
            }
        }
        int stable = stab.update(detected);

        warn_det_t dets[16];
        int n_dets = 0;
        for (const auto &r : results) {
            if (n_dets < 16) {
                dets[n_dets++] = {r.category, r.score, r.box[0], r.box[1], r.box[2], r.box[3]};
            }
        }
        warn_result_t warn = warning.update(dets, n_dets);
        alert_output_set(warn.level);
        // 필터가 유지한 이전 위험에 현재 프레임의 다른 물체를 잘못 붙이지 않는다.
        if (warn.level == WARN_SAFE) {
            warning_sent = false;
        } else if (!warning_sent && warn.level == WARN_DANGER &&
                   warn.has_object && warn.in_path && warn.raw_level == WARN_DANGER &&
                   warn.object.category >= 0 && warn.object.category <= 2) {
            log_warning_motion();
            publish_warning(warn.object.category + 1, warn.level, frame_generation);
            warning_sent = true;
        }

        printf("#%lu t %lld %.1f fps | pre %d model %d post %d ms | chip %.0f C | rgb %d %d %d | best p %.2f pole %.2f obs %.2f | %d box | st %d%d%d | warn %s",
               (unsigned long)frame++,
               (long long)(now / 1000),
               fps,
               (int)((t1 - t0) / 1000),
               (int)((t2 - t1b) / 1000),
               (int)((t3 - t2) / 1000),
               celsius,
               mean[0],
               mean[1],
               mean[2],
               best[0],
               best[1],
               best[2],
               (int)results.size(),
               stable & 1,
               (stable >> 1) & 1,
               (stable >> 2) & 1,
               warn_level_name(warn.level));
        bool hot = temp && celsius >= TEMP_WARN_C;
        if (hot) {
            printf(" | HOT");
        }
        for (const auto &r : results) {
            const char *name = (r.category >= 0 && r.category < 3) ? CLASS_NAMES[r.category] : "?";
            printf(" | %s %.2f (%d,%d)-(%d,%d)", name, r.score, r.box[0], r.box[1], r.box[2], r.box[3]);
        }
        printf("\n");

        if (warn.changed) {
            print_warning_change(warn);
        }

        bool has_box = !results.empty();
        const char *tag = nullptr;
        bool event_mode = mode == MODE_EVENT || mode == MODE_WATCH;
        bool tune_next = false;
        if (mode == MODE_TUNE) {
            if (++tune_count >= TUNE_SETTLE + TUNE_MEASURE) { // this preset is done: send its picture
                tag = "tune";
                tune_next = true;
            }
        } else if (event_mode && EVENT_ON_STABLE && stable != stable_prev) {
            tag = (stable & ~stable_prev) ? "appear" : "gone"; // a class turned ON / only turned OFF
        } else if (event_mode && !EVENT_ON_STABLE && has_box != had_box) {
            tag = has_box ? "appear" : "gone";
        } else if (mode == MODE_WATCH && frame % PREVIEW_EVERY == 0) {
            tag = "preview";
        } else if (mode == MODE_STREAM || auto_now) {
            tag = "stream";
        } else if (cmd == 's') {
            tag = "request";
        }
        had_box = has_box;
        stable_prev = stable;
        if (want_snapshot && (tag || wifi_snapshot)) {
            send_snapshot(snap, input, results, cam_w, cam_h, tag, wifi_snapshot);
        }
        if (tune_next) {
            tune_idx = (tune_idx + 1) % CAM_PRESET_COUNT;
            tune_count = 0;
            tuner.apply(sensor, tune_idx);
            printf("TUNE %d %d %d %s\n", tune_idx, CAM_PRESET_COUNT, TUNE_SETTLE, CAM_PRESETS[tune_idx].name);
        }

        if (temp && celsius >= TEMP_STOP_C) {
            printf("TEMP_STOP chip %.0f C >= %.0f C. Inference paused. Unplug the board if this keeps happening.\n",
                   celsius,
                   TEMP_STOP_C);
            alert_output_set(WARN_SAFE);
            warning = Warning{};
            warning_sent = false;
            cooling = true;
        }
        const int64_t finished = esp_timer_get_time();
        const int64_t active_us = finished - sample_start;
        ++measured_frames;
        inference_us += t2 - t1b;
        const int64_t frame_service_us = finished - t0;
        service_us += frame_service_us; // Includes warning, serial output and any snapshot.
        if (frame_service_us > max_service_us) max_service_us = frame_service_us;
        if (active_us >= 10000000) {
            int incoming = 0;
            if (arrivals && pcnt_unit_get_count(arrivals, &incoming) == ESP_OK) {
                pcnt_unit_clear_count(arrivals);
                ESP_LOGI(TAG, "[CAM] sensor_frames=%d processed=%u window=%.2fs sensor=%.2f fps avg_service=%.2f ms max_service=%.2f ms",
                         incoming, measured_frames, active_us / 1e6, incoming * 1e6 / active_us,
                         service_us / (1000.0 * measured_frames), max_service_us / 1000.0);
            }
            ESP_LOGI(TAG, "[FPS] frames=%u active=%.2fs inference=%.2f fps pipeline=%.2f fps avg_inference=%.2f ms",
                     measured_frames, active_us / 1e6, measured_frames * 1e6 / inference_us,
                     measured_frames * 1e6 / active_us, inference_us / (1000.0 * measured_frames));
            if (pacing) {
                const int64_t margin_us = BENCH_FRAME_PERIOD_US - max_service_us;
                ESP_LOGI(TAG, "[PACE] target=4 fps period=250 ms margin_at_max_service=%.2f ms",
                         margin_us / 1000.0);
            }
            measured_frames = 0;
            service_us = inference_us = 0;
            max_service_us = 0;
            sample_start = finished;
        }
        vTaskDelay(1); // Yield to the idle task.
    }
}


