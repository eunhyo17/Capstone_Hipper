#include "s4_outputs.h"
#include "driver/gpio.h"
#include "driver/rmt_tx.h"

static rmt_channel_handle_t channel;
static rmt_encoder_handle_t encoder;

esp_err_t s4_led_set(uint8_t red, uint8_t green, uint8_t blue)
{
    const uint8_t grb[] = {green, red, blue};
    rmt_symbol_word_t frame[25] = {0};
    for (unsigned i = 0; i < 24; ++i) {
        /* Limit each external RGB LED channel to 30 of 255. */
        uint8_t value = (grb[i / 8] * 30u) / 255u;
        bool one = value & (0x80u >> (i % 8));
        frame[i].level0 = 1;
        frame[i].duration0 = one ? 8 : 4;
        frame[i].duration1 = one ? 4 : 8;
    }
    /* End the GRB frame with 320 us LOW at 10 MHz. */
    frame[24].duration0 = 1600;
    frame[24].duration1 = 1600;
    const rmt_transmit_config_t tx = {0};
    esp_err_t err = rmt_transmit(channel, encoder, frame, sizeof(frame), &tx);
    if (err != ESP_OK) return err;
    return rmt_tx_wait_all_done(channel, -1);
}

void s4_motor_set(bool on)
{
    ESP_ERROR_CHECK(gpio_set_level(GPIO_NUM_2, on));
}

void s4_outputs_init(void)
{
    s4_motor_set(false);
    ESP_ERROR_CHECK(gpio_set_direction(GPIO_NUM_2, GPIO_MODE_OUTPUT));
    const rmt_tx_channel_config_t cfg = {
        .gpio_num = GPIO_NUM_1,
        .clk_src = RMT_CLK_SRC_DEFAULT,
        .resolution_hz = 10000000,
        .mem_block_symbols = 48,
        .trans_queue_depth = 1,
    };
    const rmt_copy_encoder_config_t copy = {0};
    ESP_ERROR_CHECK(rmt_new_tx_channel(&cfg, &channel));
    ESP_ERROR_CHECK(rmt_new_copy_encoder(&copy, &encoder));
    ESP_ERROR_CHECK(rmt_enable(channel));
    ESP_ERROR_CHECK(s4_led_set(0, 0, 0));
}
