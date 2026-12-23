#include "peripherals.h"
#include "driver/rmt_tx.h"
#include "esp_check.h"
static const char *TAG = "camera_led";

// B1 회로의 단일 WS2812 촬영 표시등. 카메라 초기화 전 켜고 실패하면 끈다.
void camera_indicator(bool active)
{
    rmt_tx_channel_config_t cfg = {};
    cfg.gpio_num = GPIO_NUM_2;
    cfg.clk_src = RMT_CLK_SRC_DEFAULT;
    cfg.resolution_hz = 10000000;
    cfg.mem_block_symbols = 48;
    cfg.trans_queue_depth = 1;
    rmt_channel_handle_t channel;
    ESP_RETURN_VOID_ON_ERROR(rmt_new_tx_channel(&cfg, &channel), TAG, "LED channel");
    rmt_copy_encoder_config_t enc_cfg = {};
    rmt_encoder_handle_t encoder;
    esp_err_t rc = rmt_new_copy_encoder(&enc_cfg, &encoder);
    if (rc == ESP_OK) {
        rc = rmt_enable(channel);
        if (rc == ESP_OK) {
            rmt_symbol_word_t symbols[25] = {};
            // 세 색에 같은 낮은 밝기(8/255)를 주어 흰색으로 표시한다.
            for (int i = 0; i < 24; ++i) {
                bool one = active && (i % 8 == 4);
                symbols[i].level0 = 1;
                symbols[i].duration0 = one ? 8 : 4;
                symbols[i].duration1 = one ? 4 : 8;
            }
            symbols[24].duration0 = 1600;
            symbols[24].duration1 = 1600; // 마지막 LOW 320 µs로 색을 래치
            rmt_transmit_config_t tx = {};
            rc = rmt_transmit(channel, encoder, symbols, sizeof(symbols), &tx);
            if (rc == ESP_OK) rc = rmt_tx_wait_all_done(channel, -1);
            rmt_disable(channel);
        }
        rmt_del_encoder(encoder);
    }
    rmt_del_channel(channel);
    if (rc != ESP_OK) ESP_LOGE(TAG, "camera LED: %s", esp_err_to_name(rc));
}

