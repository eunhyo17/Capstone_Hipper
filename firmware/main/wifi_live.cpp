#include "wifi_live.h"

#include <atomic>
#include <cstdlib>
#include <cstring>

#include "esp_event.h"
#include "esp_heap_caps.h"
#include "esp_http_server.h"
#include "esp_log.h"
#include "esp_netif.h"
#include "esp_timer.h"
#include "esp_wifi.h"
#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"

namespace {
constexpr char TAG[] = "wifi_live";
constexpr char SSID[] = "YOUR_SSID";
constexpr char PASSWORD[] = "YOUR_PASSWORD";
constexpr int64_t MAX_FRAME_AGE_US = 2000000;
std::atomic<bool> frame_requested{false};
SemaphoreHandle_t jpeg_lock;
uint8_t *latest_jpeg;
size_t latest_length;
int64_t latest_time;

constexpr char PAGE[] = R"HTML(<!doctype html>
<html lang="ko"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Hipper LIVE</title>
<style>
body{margin:24px auto;padding:0 16px;max-width:864px;background:#111;color:#eee;font:16px system-ui}
img{display:block;width:100%;max-width:864px;aspect-ratio:9/7;background:#222}
</style>
<h1>Hipper LIVE</h1>
<img id="camera" alt="HIPPER 탐지 화면">
<p id="status">카메라 영상 대기 중</p>
<script>
const camera = document.getElementById('camera');
const status = document.getElementById('status');
let current;
async function refresh() {
    const timeout = new AbortController();
    const timer = setTimeout(() => timeout.abort(), 2000);
    try {
        const response = await fetch('/frame.jpg', {cache:'no-store', signal:timeout.signal});
        if (!response.ok) throw new Error();
        const next = URL.createObjectURL(await response.blob());
        camera.src = next;
        if (current) URL.revokeObjectURL(current);
        current = next;
        status.textContent = '최근 수신 ' + new Date().toLocaleTimeString();
    } catch {
        status.textContent = '새 영상 대기 중';
    } finally {
        clearTimeout(timer);
        setTimeout(refresh, 350);
    }
}
refresh();
</script>
</html>)HTML";

esp_err_t serve_page(httpd_req_t *request)
{
    httpd_resp_set_type(request, "text/html; charset=utf-8");
    return httpd_resp_send(request, PAGE, sizeof(PAGE) - 1);
}

esp_err_t serve_frame(httpd_req_t *request)
{
    frame_requested.store(true);
    uint8_t *copy = nullptr;
    size_t size = 0;
    xSemaphoreTake(jpeg_lock, portMAX_DELAY);
    if (latest_jpeg && esp_timer_get_time() - latest_time <= MAX_FRAME_AGE_US) {
        size = latest_length;
        copy = static_cast<uint8_t *>(heap_caps_malloc(size, MALLOC_CAP_SPIRAM));
        if (copy) std::memcpy(copy, latest_jpeg, size);
    }
    xSemaphoreGive(jpeg_lock);

    httpd_resp_set_hdr(request, "Cache-Control", "no-store");
    if (!copy) {
        httpd_resp_set_status(request, "503 Service Unavailable");
        return httpd_resp_sendstr(request, "Waiting for a camera frame");
    }

    httpd_resp_set_type(request, "image/jpeg");
    esp_err_t result = httpd_resp_send(request, reinterpret_cast<char *>(copy), size);
    std::free(copy);
    return result;
}

esp_err_t start_http_server()
{
    httpd_config_t config = HTTPD_DEFAULT_CONFIG();
    config.max_open_sockets = 3;
    config.lru_purge_enable = true;
    config.send_wait_timeout = 2;
    httpd_handle_t server = nullptr;
    esp_err_t err = httpd_start(&server, &config);
    if (err != ESP_OK) return err;

    httpd_uri_t page = {};
    page.uri = "/";
    page.method = HTTP_GET;
    page.handler = serve_page;
    err = httpd_register_uri_handler(server, &page);
    if (err == ESP_OK) {
        httpd_uri_t frame = page;
        frame.uri = "/frame.jpg";
        frame.handler = serve_frame;
        err = httpd_register_uri_handler(server, &frame);
    }
    if (err != ESP_OK) httpd_stop(server);
    return err;
}

esp_err_t start_demo_ap()
{
    esp_err_t err = esp_netif_init();
    if (err != ESP_OK) return err;
    err = esp_event_loop_create_default();
    if (err != ESP_OK) return err;
    if (!esp_netif_create_default_wifi_ap()) return ESP_ERR_NO_MEM;
    wifi_init_config_t init = WIFI_INIT_CONFIG_DEFAULT();
    init.nvs_enable = 0;
    // A low-rate preview shares internal RAM with BLE and the camera.
    init.static_rx_buf_num = 6;
    init.dynamic_rx_buf_num = 12;
    init.dynamic_tx_buf_num = 12;
    err = esp_wifi_init(&init);
    if (err != ESP_OK) return err;

    wifi_config_t config = {};
    std::memcpy(config.ap.ssid, SSID, sizeof(SSID));
    std::memcpy(config.ap.password, PASSWORD, sizeof(PASSWORD));
    config.ap.ssid_len = sizeof(SSID) - 1;
    config.ap.channel = 6;
    config.ap.max_connection = 2;
    config.ap.authmode = WIFI_AUTH_WPA2_PSK;
    err = esp_wifi_set_mode(WIFI_MODE_AP);
    if (err != ESP_OK) return err;
    err = esp_wifi_set_config(WIFI_IF_AP, &config);
    if (err != ESP_OK) return err;
    return esp_wifi_start();
}
}

void start_wifi_live()
{
    jpeg_lock = xSemaphoreCreateMutex();
    if (!jpeg_lock) {
        ESP_LOGE(TAG, "Wi-Fi LIVE: no snapshot lock");
        return;
    }
    esp_err_t err = start_demo_ap();
    if (err == ESP_OK) {
        err = start_http_server();
        if (err != ESP_OK) esp_wifi_stop();
    }
    if (err != ESP_OK) {
        ESP_LOGE(TAG, "Wi-Fi LIVE startup failed: %s", esp_err_to_name(err));
        return;
    }
    ESP_LOGI(TAG, "Wi-Fi LIVE ready: %s, http://192.168.4.1", SSID);
}

bool wifi_live_frame_requested()
{
    return frame_requested.exchange(false);
}

void wifi_live_publish(uint8_t *jpeg, size_t length)
{
    xSemaphoreTake(jpeg_lock, portMAX_DELAY);
    uint8_t *old = latest_jpeg;
    latest_jpeg = jpeg;
    latest_length = length;
    latest_time = esp_timer_get_time();
    xSemaphoreGive(jpeg_lock);
    std::free(old);
}
