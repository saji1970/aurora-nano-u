// OV2640 camera as a webcam. The camera has power only while an app on the
// laptop is using it, and its LED is wired to that same supply.
#include "board.h"
#include "esp_camera.h"
#include "esp_heap_caps.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "tusb.h"
#include "usb_desc.h"

static volatile bool s_running;
static TaskHandle_t s_task;
static uint8_t *s_frame;
#define FRAME_MAX (96 * 1024)

bool camera_running(void) { return s_running; }

static esp_err_t camera_on(void)
{
    camera_config_t c = {
        .pin_pwdn = -1, .pin_reset = -1, .pin_xclk = PIN_CAM_XCLK, .pin_sccb_sda = -1, .pin_sccb_scl = -1,
        .pin_d7 = PIN_CAM_D7, .pin_d6 = PIN_CAM_D6, .pin_d5 = PIN_CAM_D5, .pin_d4 = PIN_CAM_D4,
        .pin_d3 = PIN_CAM_D3, .pin_d2 = PIN_CAM_D2, .pin_d1 = PIN_CAM_D1, .pin_d0 = PIN_CAM_D0,
        .pin_vsync = PIN_CAM_VSYNC, .pin_href = PIN_CAM_HREF, .pin_pclk = PIN_CAM_PCLK,
        .xclk_freq_hz = 20000000, .ledc_timer = LEDC_TIMER_0, .ledc_channel = LEDC_CHANNEL_0,
        .pixel_format = PIXFORMAT_JPEG, .frame_size = FRAMESIZE_VGA, .jpeg_quality = 12, .fb_count = 2,
        .fb_location = CAMERA_FB_IN_PSRAM, .grab_mode = CAMERA_GRAB_LATEST, .sccb_i2c_port = I2C_NUM_0,
    };
    board_out(X_CAM_EN, true);
    vTaskDelay(pdMS_TO_TICKS(30));
    esp_err_t e = branch_take(BRANCH_CAMERA);          // fails if the CAMERA jumper is off
    if (e == ESP_OK) {
        e = esp_camera_init(&c);
        branch_give();
    }
    if (e != ESP_OK) {
        board_out(X_CAM_EN, false);
        usb_printf("{\"camera\":\"%s\"}\n", e == ESP_ERR_INVALID_STATE ? "no power: is the CAMERA jumper on?"
                                                                      : "not answering: check the camera cable");
        return e;
    }
    s_running = true;
    usb_printf("{\"camera\":\"on\"}\n");
    return ESP_OK;
}

void camera_off(void)
{
    if (s_running) {
        s_running = false;
        esp_camera_deinit();
        usb_printf("{\"camera\":\"off\"}\n");
    }
    board_out(X_CAM_EN, false);
}

void tud_video_frame_xfer_complete_cb(uint_fast8_t ctl, uint_fast8_t stm)
{
    (void)ctl; (void)stm;
    xTaskNotifyGive(s_task);
}

int tud_video_commit_cb(uint_fast8_t ctl, uint_fast8_t stm, video_probe_and_commit_control_t const *p)
{
    (void)ctl; (void)stm; (void)p;
    return VIDEO_ERROR_NONE;                           // one size, one speed
}

static void camera_task(void *arg)
{
    (void)arg;
    for (;;) {
        if (!tud_video_n_streaming(0, 0)) {
            if (s_running) camera_off();
            vTaskDelay(pdMS_TO_TICKS(20));
            continue;
        }
        if (!s_running && camera_on() != ESP_OK) {
            vTaskDelay(pdMS_TO_TICKS(2000));           // try again while the app is waiting
            continue;
        }
        camera_fb_t *fb = esp_camera_fb_get();
        if (!fb) continue;
        size_t n = fb->len;
        bool ok = n <= FRAME_MAX;
        if (ok) memcpy(s_frame, fb->buf, n);
        esp_camera_fb_return(fb);
        ulTaskNotifyTake(pdTRUE, 0);
        if (ok && tud_video_n_frame_xfer(0, 0, s_frame, n))
            ulTaskNotifyTake(pdTRUE, pdMS_TO_TICKS(500));
    }
}

void camera_start(void)
{
    s_frame = heap_caps_malloc(FRAME_MAX, MALLOC_CAP_SPIRAM);
    xTaskCreatePinnedToCore(camera_task, "camera", 4096, NULL, 5, &s_task, 1);
}
