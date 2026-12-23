#include "alert_output.h"
#include "driver/gpio.h"
#include "esp_timer.h"
#include "esp_check.h"
#include <atomic>

static int s_led = -1, s_led_on = 0, s_motor = -1, s_motor_on = 1;
static std::atomic<warn_level_t> s_level{WARN_SAFE};
static unsigned s_tick = 0; // 50ms마다 1씩 증가

static void write_pins(bool on)
{
    if (s_led >= 0) {
        gpio_set_level((gpio_num_t)s_led, on ? s_led_on : !s_led_on);
    }
    if (s_motor >= 0) {
        gpio_set_level((gpio_num_t)s_motor, on ? s_motor_on : !s_motor_on);
    }
}

static void on_timer(void *)
{
    auto level = s_level.load(std::memory_order_relaxed);
    s_tick++;
    bool on = false;
    if (level == WARN_DANGER) {
        on = (s_tick % 6) < 3; // 150ms 켜짐, 150ms 꺼짐
    }
    write_pins(on);
}

void alert_output_init(int led_gpio, int led_on_level, int motor_gpio, int motor_on_level)
{
    s_led = led_gpio, s_led_on = led_on_level, s_motor = motor_gpio, s_motor_on = motor_on_level;
    // Latch inactive levels before enabling outputs.
    write_pins(false);
    if (s_led >= 0) {
        gpio_set_direction((gpio_num_t)s_led, GPIO_MODE_OUTPUT);
    }
    if (s_motor >= 0) {
        gpio_set_direction((gpio_num_t)s_motor, GPIO_MODE_OUTPUT);
    }
    esp_timer_create_args_t args = {};
    args.callback = on_timer;
    args.name = "alert";
    esp_timer_handle_t timer;
    ESP_RETURN_VOID_ON_ERROR(esp_timer_create(&args, &timer), "alert", "timer create");
    if (esp_timer_start_periodic(timer, 50000) != ESP_OK) {
        ESP_LOGE("alert", "timer start failed");
        esp_timer_delete(timer);
    }
}

void alert_output_set(warn_level_t level)
{
    s_level.store(level, std::memory_order_relaxed);
}

