#include "peripherals.h"
#include <initializer_list>
#include <cmath>
#include <cstring>
#include <atomic>
#include "driver/i2c_master.h"
#include "driver/gpio.h"
#include "esp_rom_sys.h"
#include "esp_timer.h"
#include "esp_check.h"
#include "esp_log.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"

static const char *TAG = "peripherals";
static constexpr int TIMEOUT_MS = 30;
static constexpr int IMU_RETRY_MS = 5000;
static constexpr unsigned MAX_CONSECUTIVE_READ_FAILURES = 3;

// Walking thresholds.
static constexpr int SAMPLE_INTERVAL_MS = 20;

static constexpr int WINDOW_SAMPLES = 50;
static constexpr float MIN_RMS_G = 0.060f;
static constexpr float MAX_DELTA_RATIO = 0.50f;
static constexpr int REQUIRED_WINDOWS = 3;
static constexpr float STRONG_RMS_G = 0.090f;
static constexpr int STRONG_WINDOW_SECONDS = 5;
static constexpr int STRONG_REQUIRED_SECONDS = 4;
static constexpr int IDLE_TIMEOUT_MS = 10000;
static std::atomic<bool> walking{false};

// Latest IMU sample.
static portMUX_TYPE sample_lock = portMUX_INITIALIZER_UNLOCKED;

struct ImuSample {
    int64_t time_us;
    int16_t ax, ay, az, gx, gy, gz;
    bool has_gyro;
};

static ImuSample latest = {};
static std::atomic<bool> imu_failed{false};

bool imu_available()
{
    portENTER_CRITICAL(&sample_lock);
    int64_t last_sample = latest.time_us;
    portEXIT_CRITICAL(&sample_lock);
    return last_sample != 0 && !imu_failed.load() &&
           esp_timer_get_time() - last_sample <= 500000;
}

void log_warning_motion()
{
    portENTER_CRITICAL(&sample_lock);
    ImuSample sample = latest;
    portEXIT_CRITICAL(&sample_lock);

    int64_t age = esp_timer_get_time() - sample.time_us;

    if (sample.time_us == 0 || age > 500000) {
        ESP_LOGI(TAG, "warning IMU sample unavailable");
        return;
    }

    if (!sample.has_gyro) {
        ESP_LOGI(TAG, "warning IMU age=%d ms, acc[g] %.2f %.2f %.2f",
                 (int)(age / 1000), sample.ax / 16384.0, sample.ay / 16384.0, sample.az / 16384.0);
        return;
    }
    ESP_LOGI(TAG,
             "warning IMU age=%d ms, acc[g] %.2f %.2f %.2f gyro[deg/s] %.1f %.1f %.1f",
             (int)(age / 1000),
             sample.ax / 16384.0,
             sample.ay / 16384.0,
             sample.az / 16384.0,
             sample.gx / 131.0,
             sample.gy / 131.0,
             sample.gz / 131.0);
}

// Big-endian signed register value.
static int16_t axis(const uint8_t *data)
{
    return static_cast<int16_t>((data[0] << 8) | data[1]);
}

// 합성 가속도 변화량 계산
static float calculate_motion(float ax, float ay, float az)
{
    float magnitude = std::sqrt(ax * ax + ay * ay + az * az);
    return std::fabs(magnitude - 1.0f);
}

// Average five 50 Hz samples into one bin; compare four seconds at 10 Hz.
static constexpr int BIN_SAMPLES = 5;
static constexpr int BINS_PER_SECOND = WINDOW_SAMPLES / BIN_SAMPLES;
static constexpr int HISTORY_BINS = 4 * BINS_PER_SECOND;

static float rhythm_score(const float (&bins)[HISTORY_BINS], float &rms)
{
    float sum = 0, squares = 0;
    for (float x : bins) {
        sum += x;
        squares += x * x;
    }
    rms = std::sqrt(squares / HISTORY_BINS);
    float mean = sum / HISTORY_BINS;
    float centered[HISTORY_BINS], energy = 0;
    for (int i = 0; i < HISTORY_BINS; ++i) {
        centered[i] = bins[i] - mean;
        energy += centered[i] * centered[i];
    }
    if (energy < 1e-6f) return 0;
    float best = 0;
    for (int lag = 4; lag <= 10; ++lag) {
        float product = 0;
        for (int i = lag; i < HISTORY_BINS; ++i)
            product += centered[i] * centered[i - lag];
        best = std::fmax(best, product / energy);
    }
    return best;
}

// MPU6050 초기화
static esp_err_t configure_imu(i2c_master_dev_handle_t dev, uint8_t id, bool &has_gyro)
{
    has_gyro = id == 0x68;
    if (id == 0x72) {
        // Bench test: use the same wake command as the S4 Arduino sketch.
        ESP_LOGW(TAG, "S4 bench test: checking accelerometer at register 0x3B");
        const uint8_t wake[] = {0x6b, 0};
        ESP_RETURN_ON_ERROR(i2c_master_transmit(dev, wake, sizeof(wake), TIMEOUT_MS), TAG, "wake");
        vTaskDelay(pdMS_TO_TICKS(100));
        return ESP_OK;
    }
    if (id != 0x68)
        return ESP_ERR_INVALID_RESPONSE;

    const uint8_t wake[] = {0x6b, 1};

    ESP_RETURN_ON_ERROR(
        i2c_master_transmit(
            dev, wake, sizeof(wake), TIMEOUT_MS),
        TAG, "wake");

    vTaskDelay(pdMS_TO_TICKS(100));

    const uint8_t ranges[] = {0x1a, 3, 0, 0};

    return i2c_master_transmit(
        dev, ranges, sizeof(ranges), TIMEOUT_MS);
}

// Check the address ACK on the pins independently of the I2C controller.
static int gpio_address_ack(uint8_t address)
{
    constexpr unsigned HALF_CLOCK_US = 20;
    if (!gpio_get_level(GPIO_NUM_5) || !gpio_get_level(GPIO_NUM_6)) return -1;

    gpio_set_level(GPIO_NUM_5, 0); // START
    esp_rom_delay_us(HALF_CLOCK_US);
    gpio_set_level(GPIO_NUM_6, 0);
    const uint8_t address_byte = address << 1;
    int ack = -1;
    for (int bit = 7; bit >= -1; --bit) {
        gpio_set_level(GPIO_NUM_5, bit < 0 || (address_byte & (1u << bit)));
        esp_rom_delay_us(HALF_CLOCK_US);
        gpio_set_level(GPIO_NUM_6, 1);
        esp_rom_delay_us(HALF_CLOCK_US);
        if (!gpio_get_level(GPIO_NUM_6)) break;
        if (bit < 0) ack = !gpio_get_level(GPIO_NUM_5);
        gpio_set_level(GPIO_NUM_6, 0);
    }
    gpio_set_level(GPIO_NUM_6, 0);
    gpio_set_level(GPIO_NUM_5, 0);
    esp_rom_delay_us(HALF_CLOCK_US);
    gpio_set_level(GPIO_NUM_6, 1);
    esp_rom_delay_us(HALF_CLOCK_US);
    gpio_set_level(GPIO_NUM_5, 1); // STOP
    esp_rom_delay_us(HALF_CLOCK_US);
    return ack;
}

// Release the I2C lines at the GPIO level, then restore the IDF master.
static bool recover_i2c_bus(i2c_master_bus_handle_t &bus,
                            const i2c_master_bus_config_t &cfg)
{
    esp_err_t err = i2c_del_master_bus(bus);
    if (err != ESP_OK) {
        ESP_LOGE(TAG, "I2C bus delete failed before GPIO recovery: %s", esp_err_to_name(err));
        return false;
    }
    bus = nullptr;

    gpio_config_t pins = {};
    pins.pin_bit_mask = (1ULL << GPIO_NUM_5) | (1ULL << GPIO_NUM_6);
    pins.mode = GPIO_MODE_INPUT_OUTPUT_OD;
    pins.pull_up_en = GPIO_PULLUP_ENABLE;
    pins.pull_down_en = GPIO_PULLDOWN_DISABLE;
    pins.intr_type = GPIO_INTR_DISABLE;
    err = gpio_config(&pins);
    if (err != ESP_OK) {
        ESP_LOGE(TAG, "I2C GPIO recovery config failed: %s", esp_err_to_name(err));
        return false;
    }

    // Open-drain high releases the line; low actively sinks it.
    gpio_set_level(GPIO_NUM_5, 1);
    gpio_set_level(GPIO_NUM_6, 1);
    esp_rom_delay_us(10);
    int sda = gpio_get_level(GPIO_NUM_5);
    int scl = gpio_get_level(GPIO_NUM_6);
    ESP_LOGW(TAG, "I2C lines before recovery: SDA=%d SCL=%d", sda, scl);

    for (int pulse = 0; pulse < 9 && sda == 0 && scl != 0; ++pulse) {
        gpio_set_level(GPIO_NUM_6, 0);
        esp_rom_delay_us(10);
        gpio_set_level(GPIO_NUM_6, 1);
        esp_rom_delay_us(10);
        sda = gpio_get_level(GPIO_NUM_5);
        scl = gpio_get_level(GPIO_NUM_6);
    }

    // Attempt a STOP: SDA low, release SCL high, then release SDA high.
    gpio_set_level(GPIO_NUM_6, 0);
    gpio_set_level(GPIO_NUM_5, 0);
    esp_rom_delay_us(10);
    gpio_set_level(GPIO_NUM_6, 1);
    esp_rom_delay_us(10);
    gpio_set_level(GPIO_NUM_5, 1);
    esp_rom_delay_us(10);
    sda = gpio_get_level(GPIO_NUM_5);
    scl = gpio_get_level(GPIO_NUM_6);
    ESP_LOGW(TAG, "I2C lines after recovery: SDA=%d SCL=%d", sda, scl);
    if (sda && scl) {
        for (uint8_t address : {0x68, 0x69}) {
            int ack = gpio_address_ack(address);
            ESP_LOGI(TAG, "IMU GPIO probe 0x%02X: %s", address,
                     ack == 1 ? "ACK" : (ack == 0 ? "NACK" : "line held low"));
        }
    }

    gpio_reset_pin(GPIO_NUM_5);
    gpio_reset_pin(GPIO_NUM_6);
    err = i2c_new_master_bus(&cfg, &bus);
    if (err != ESP_OK) {
        ESP_LOGE(TAG, "I2C master restore failed: %s", esp_err_to_name(err));
        bus = nullptr;
        return false;
    }
    return sda != 0 && scl != 0;
}

static esp_err_t read_imu_register(i2c_master_dev_handle_t dev, uint8_t reg,
                                   uint8_t *data, size_t size, bool split)
{
    if (!split) return i2c_master_transmit_receive(dev, &reg, 1, data, size, TIMEOUT_MS);

    esp_err_t err = i2c_master_transmit(dev, &reg, 1, TIMEOUT_MS);
    if (err != ESP_OK) return err;
    return i2c_master_receive(dev, data, size, TIMEOUT_MS);
}

static i2c_master_dev_handle_t find_imu(i2c_master_bus_handle_t bus, bool &has_gyro,
                                        bool &split_read)
{
    // Match the standalone diagnostic: confirm the device with a register read.
    for (int addr : {0x68, 0x69}) {
        for (unsigned clock_hz : {100000u, 50000u, 25000u}) {
            i2c_device_config_t device = {};
            device.dev_addr_length = I2C_ADDR_BIT_LEN_7;
            device.device_address = addr;
            device.scl_speed_hz = clock_hz;
            i2c_master_dev_handle_t dev = nullptr;
            esp_err_t err = i2c_master_bus_add_device(bus, &device, &dev);
            if (err != ESP_OK) {
                ESP_LOGW(TAG, "IMU add device 0x%02X: %s", addr, esp_err_to_name(err));
                continue;
            }
            uint8_t id = 0;
            for (bool split : {false, true}) {
                err = read_imu_register(dev, 0x75, &id, 1, split);
                if (err != ESP_OK) {
                    ESP_LOGI(TAG, "IMU 0x%02X @ %u kHz (%s): %s", addr,
                             clock_hz / 1000, split ? "STOP" : "restart", esp_err_to_name(err));
                    continue;
                }
                ESP_LOGI(TAG, "IMU 0x%02X @ %u kHz (%s): WHO_AM_I=0x%02X", addr,
                         clock_hz / 1000, split ? "STOP" : "restart", id);
                err = configure_imu(dev, id, has_gyro);
                if (err == ESP_OK) {
                    split_read = split;
                    return dev;
                }
                ESP_LOGW(TAG, "IMU configure 0x%02X: %s", addr, esp_err_to_name(err));
            }
            ESP_ERROR_CHECK_WITHOUT_ABORT(i2c_master_bus_rm_device(dev));
        }
    }
    return nullptr;
}

// IMU FreeRTOS 태스크
static void imu_task(void *)
{
    i2c_master_bus_config_t cfg = {};

    cfg.i2c_port = I2C_NUM_0;
    cfg.sda_io_num = GPIO_NUM_5;
    cfg.scl_io_num = GPIO_NUM_6;
    cfg.clk_source = I2C_CLK_SRC_DEFAULT;
    cfg.glitch_ignore_cnt = 7;
    cfg.flags.enable_internal_pullup = true;

    i2c_master_bus_handle_t bus = nullptr;
    vTaskDelay(pdMS_TO_TICKS(400));

    for (;;) {
        if (bus == nullptr) {
            esp_err_t bus_err = i2c_new_master_bus(&cfg, &bus);
            if (bus_err != ESP_OK) {
                ESP_LOGE(TAG, "IMU bus restore failed: %s", esp_err_to_name(bus_err));
                imu_failed.store(true);
                vTaskDelay(pdMS_TO_TICKS(IMU_RETRY_MS));
                continue;
            }
        }

        bool has_gyro = false;
        bool split_read = false;
        i2c_master_dev_handle_t dev = find_imu(bus, has_gyro, split_read);
        if (!dev) {
            // Recreate the controller if all address and speed combinations fail.
            ESP_LOGW(TAG, "IMU probe/config failed; recovering I2C0 and retrying");
            if (recover_i2c_bus(bus, cfg)) {
                dev = find_imu(bus, has_gyro, split_read);
            }
        }

        if (dev) {
            uint8_t data[14] = {}, start = 0x3b;
            const size_t sample_bytes = has_gyro ? sizeof(data) : 6;
            unsigned count = 0;
            float sum_sq = 0, delta_sq = 0, previous = 0;
            float bins[HISTORY_BINS] = {}, bin_sum = 0;
            int valid_bins = 0;
            bool strong_seconds[STRONG_WINDOW_SECONDS] = {};
            int strong_index = 0, seconds_seen = 0;
            int consecutive = 0;
            int64_t last_walk_ms = 0;

            unsigned read_failures = 0;
            for (;;) {
                const esp_err_t sample_err = read_imu_register(
                    dev, start, data, sample_bytes, split_read);
                if (sample_err != ESP_OK) {
                    ++read_failures;
                    ESP_LOGW(TAG, "IMU sample read failed (%u/%u): %s",
                             read_failures, MAX_CONSECUTIVE_READ_FAILURES,
                             esp_err_to_name(sample_err));
                    if (read_failures >= MAX_CONSECUTIVE_READ_FAILURES) break;
                    // Keep the last valid sample during a brief retry. Its age limit still applies.
                    vTaskDelay(pdMS_TO_TICKS(SAMPLE_INTERVAL_MS));
                    continue;
                }
                if (read_failures > 0) {
                    ESP_LOGI(TAG, "IMU sample read recovered after %u failures", read_failures);
                    read_failures = 0;
                }

                ImuSample sample{
                    esp_timer_get_time(),
                    axis(data),
                    axis(data + 2),
                    axis(data + 4),
                    axis(data + 8),
                    axis(data + 10),
                    axis(data + 12),
                    has_gyro
                };

                portENTER_CRITICAL(&sample_lock);
                latest = sample;
                portEXIT_CRITICAL(&sample_lock);

                const float ax = sample.ax / 16384.0f;
                const float ay = sample.ay / 16384.0f;
                const float az = sample.az / 16384.0f;

                float motion = calculate_motion(ax, ay, az);
                if (count > 0) {
                    float delta = motion - previous;
                    delta_sq += delta * delta;
                }
                bin_sum += motion;
                if ((count + 1) % BIN_SAMPLES == 0) {
                    bins[valid_bins++] = bin_sum / BIN_SAMPLES;
                    bin_sum = 0;
                }
                previous = motion;
                sum_sq += motion * motion;
                if (++count == WINDOW_SAMPLES) {
                    float rms = std::sqrt(sum_sq / count);
                    float delta_rms = std::sqrt(delta_sq / (count - 1));
                    bool candidate = rms >= MIN_RMS_G && delta_rms <= MAX_DELTA_RATIO * rms;
                    if (!candidate) consecutive = 0;
                    else if (consecutive < REQUIRED_WINDOWS) ++consecutive;
                    int64_t now = esp_timer_get_time() / 1000;
                    float rhythm_rms = 0, score = 0;
                    float bin_energy = 0;
                    for (int i = valid_bins - BINS_PER_SECOND; i < valid_bins; ++i)
                        bin_energy += bins[i] * bins[i];
                    float smooth_rms = std::sqrt(bin_energy / BINS_PER_SECOND);
                    bool strong_now = smooth_rms >= STRONG_RMS_G;
                    strong_seconds[strong_index] = strong_now;
                    strong_index = (strong_index + 1) % STRONG_WINDOW_SECONDS;
                    if (seconds_seen < STRONG_WINDOW_SECONDS) ++seconds_seen;
                    int strong_count = 0;
                    for (bool high : strong_seconds) strong_count += high;
                    bool sustained = seconds_seen == STRONG_WINDOW_SECONDS && strong_now &&
                                     strong_count >= STRONG_REQUIRED_SECONDS;
                    if (valid_bins == HISTORY_BINS) {
                        score = rhythm_score(bins, rhythm_rms);
                        valid_bins -= BINS_PER_SECOND;
                        std::memmove(bins, bins + BINS_PER_SECOND, valid_bins * sizeof(float));
                    }
                    bool rhythmic = rhythm_rms >= 0.070f && score >= 0.40f;
                    if (consecutive == REQUIRED_WINDOWS || rhythmic || sustained) {
                        last_walk_ms = now;
                        if (!walking.exchange(true)) ESP_LOGI(TAG, "ACTIVE: Walking detected");
                    } else if (walking.load() && now - last_walk_ms >= IDLE_TIMEOUT_MS) {
                        walking.store(false);
                        ESP_LOGI(TAG, "IDLE: Walking stopped");
                    }
                    ESP_LOGI(TAG, "R7 rms_g=%.3f delta_rms_g=%.3f consecutive=%d rhythm_rms=%.3f score=%.3f smooth_rms=%.3f strong_count=%d sustained=%d",
                             rms, delta_rms, consecutive, rhythm_rms, score, smooth_rms, strong_count, (int)sustained);
                    count = 0;
                    sum_sq = delta_sq = 0;
                }
                imu_failed.store(false);

                vTaskDelay(
                    pdMS_TO_TICKS(SAMPLE_INTERVAL_MS));
            }

            // Stop using the sensor after consecutive failures and run the existing recovery.
            imu_failed.store(true);
            walking.store(false);
            portENTER_CRITICAL(&sample_lock);
            latest = {};
            portEXIT_CRITICAL(&sample_lock);

            i2c_master_bus_rm_device(dev);
            esp_err_t reset_err = i2c_master_bus_reset(bus);
            if (reset_err != ESP_OK) {
                ESP_LOGE(TAG, "I2C bus reset failed: %s", esp_err_to_name(reset_err));
            }
        }

        imu_failed.store(true);
        ESP_LOGW(TAG, "IMU unavailable; retry in %d ms", IMU_RETRY_MS);
        vTaskDelay(pdMS_TO_TICKS(IMU_RETRY_MS));
    }
}

bool is_walking()
{
    return walking.load();
}

void start_imu()
{
    if (xTaskCreate(
            imu_task, "mpu6050",
            4096, nullptr, 3, nullptr) != pdPASS) {

        ESP_LOGE(TAG, "IMU task unavailable");
        imu_failed.store(true);
    }
}
