// Aurora glasses demo board, rev A.
//
// Plug the board into a laptop: it is a mouse, a keyboard, a webcam and a
// serial port. The serial port sends one JSON object per line and takes these
// commands: "status", "mode android", "mode laptop", "bright 0-100",
// "text <line> <words>", "touch" (raw touchpad readings, on/off).
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "board.h"
#include "driver/gpio.h"
#include "driver/rtc_io.h"
#include "esp_sleep.h"
#include "esp_timer.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "nvs_flash.h"
#include "tusb.h"

static bool s_touch_debug;

void board_sleep(void)
{
    usb_printf("{\"power\":\"off\"}\n");
    vTaskDelay(pdMS_TO_TICKS(100));
    camera_off();
    projector_off();
    usb_stop();
    board_all_off();
    while (!gpio_get_level(PIN_BTN_POWER)) vTaskDelay(pdMS_TO_TICKS(10));   // wait for the button to be let go
    vTaskDelay(pdMS_TO_TICKS(100));
    rtc_gpio_pullup_en(PIN_BTN_POWER);
    esp_sleep_enable_ext0_wakeup(PIN_BTN_POWER, 0);
    esp_deep_sleep_start();
}

static void print_status(void)
{
    #define YN(b) (board_on(b) ? "true" : "false")
    usb_printf("{\"status\":{\"touch\":%s,\"gyro\":%s,\"lidar\":%s,\"projector\":%s,\"camera\":%s,"
               "\"mode\":\"%s\",\"nano\":\"%s\"}}\n",
               YN(X_TOUCH_ON), YN(X_IMU_3V3), YN(X_LID_3V3), YN(X_PROJ_3V3), camera_running() ? "true" : "false",
               buttons_android_mode() ? "android" : "laptop", nano_status());
}

static void command(char *s)
{
    if (!strcmp(s, "status")) print_status();
    else if (!strcmp(s, "mode android")) buttons_set_android_mode(true);
    else if (!strcmp(s, "mode laptop")) buttons_set_android_mode(false);
    else if (!strncmp(s, "bright ", 7)) projector_brightness(atoi(s + 7));
    else if (!strcmp(s, "touch")) s_touch_debug = !s_touch_debug;
    else if (!strncmp(s, "text ", 5)) {
        char *words;
        long line = strtol(s + 5, &words, 10);
        projector_text(line, *words == ' ' ? words + 1 : words);
    }
}

static void read_commands(void)
{
    static char line[96];
    static size_t n;
    while (tud_cdc_available()) {
        char c = tud_cdc_read_char();
        if (c == '\n' || c == '\r') {
            line[n] = 0;
            if (n) command(line);
            n = 0;
        } else if (n < sizeof line - 1) {
            line[n++] = c;
        }
    }
}

static void print_lidar(const lidar_frame_t *f)
{
    char b[64 * 6 + 1];
    size_t k = 0;
    for (int i = 0; i < 64; i++) k += snprintf(b + k, sizeof b - k, "%s%d", i ? "," : "", f->mm[i]);
    usb_printf("{\"lidar\":[%s]}\n", b);
}

void app_main(void)
{
    esp_err_t e = nvs_flash_init();
    if (e == ESP_ERR_NVS_NO_FREE_PAGES || e == ESP_ERR_NVS_NEW_VERSION_FOUND) {
        nvs_flash_erase();
        nvs_flash_init();
    }
    usb_start();                                       // first, so a wiring fault still shows up on the laptop
    if (board_init() != ESP_OK)
        for (;; vTaskDelay(pdMS_TO_TICKS(1000)))
            usb_printf("{\"fault\":\"the button and jumper chip (U7) or the I2C switch (U8) is not answering\"}\n");
    ESP_ERROR_CHECK(board_spi_init());
    buttons_start();
    touchpad_start();
    camera_start();
    imu_start();
    lidar_start();
    projector_start();
    nano_start();

    uint32_t last_frame = 0, tick = 0;
    static lidar_frame_t f;
    projector_text(0, "AURORA");
    for (;; tick++) {
        vTaskDelay(pdMS_TO_TICKS(50));
        read_commands();
        imu_sample_t s = imu_get();
        if (s.ok) usb_printf("{\"imu\":[%.3f,%.3f,%.3f,%.2f,%.2f,%.2f]}\n", s.ax, s.ay, s.az, s.gx, s.gy, s.gz);
        lidar_get(&f);
        if (f.ok && f.frame != last_frame) {
            last_frame = f.frame;
            print_lidar(&f);
        }
        if (s_touch_debug) {
            char b[96];
            touchpad_print(b, sizeof b);
            usb_printf("{\"touch\":[%s]}\n", b);
        }
        if (tick % 20 == 0) {
            char t[24];
            int m = f.mm[27];                          // one of the four middle zones
            snprintf(t, sizeof t, f.ok && m > 0 ? "AHEAD %d CM" : "AHEAD --", m / 10);
            projector_text(2, t);
            print_status();
        }
    }
}
