// Six buttons.
//   laptop mode (default): volume keys, Home, Esc for back, Enter, F7 for a short press of power
//   Android mode:          volume, Home, Back, Enter and Power as Android's own keys
// Hold BACK and ENTER together for 3 seconds to change mode (remembered).
// Hold POWER for 2 seconds to switch the board off; press it to switch on again.
#include "board.h"
#include "class/hid/hid.h"
#include "driver/gpio.h"
#include "esp_timer.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "nvs.h"

enum { B_VOL_UP, B_VOL_DN, B_HOME, B_BACK, B_ENTER, B_POWER, B_COUNT };
static const char *const s_name[B_COUNT] = {"VOL+", "VOL-", "HOME", "BACK", "ENTER", "POWER"};
static bool s_android;

bool buttons_android_mode(void) { return s_android; }

void buttons_set_android_mode(bool on)
{
    nvs_handle_t h;
    s_android = on;
    if (nvs_open("aurora", NVS_READWRITE, &h) == ESP_OK) {
        nvs_set_u8(h, "android", on);
        nvs_commit(h);
        nvs_close(h);
    }
    usb_printf("{\"mode\":\"%s\"}\n", on ? "android" : "laptop");
}

static void act(int b)
{
    switch (b) {
    case B_VOL_UP: usb_consumer(HID_USAGE_CONSUMER_VOLUME_INCREMENT); break;
    case B_VOL_DN: usb_consumer(HID_USAGE_CONSUMER_VOLUME_DECREMENT); break;
    case B_HOME:   s_android ? usb_consumer(0x0223) : usb_key(HID_KEY_HOME); break;     // AC Home
    case B_BACK:   s_android ? usb_consumer(0x0224) : usb_key(HID_KEY_ESCAPE); break;   // AC Back
    case B_ENTER:  usb_key(HID_KEY_ENTER); break;
    case B_POWER:  s_android ? usb_consumer(0x0030) : usb_key(HID_KEY_F7); break;       // Power
    }
}

static void buttons_task(void *arg)
{
    (void)arg;
    uint8_t stable = 0, count[B_COUNT] = {0};
    int64_t t_down[B_COUNT] = {0}, repeat = 0, both = 0;
    bool combo = false;
    for (;; vTaskDelay(pdMS_TO_TICKS(8))) {
        uint16_t in;
        if (board_inputs(&in) != ESP_OK) continue;
        uint8_t now = ~in & 0x1F;                          // P00..P04, low = pressed
        if (!gpio_get_level(PIN_BTN_POWER)) now |= 1 << B_POWER;
        int64_t t = esp_timer_get_time() / 1000;

        for (int b = 0; b < B_COUNT; b++) {
            bool raw = now >> b & 1, was = stable >> b & 1;
            count[b] = raw != was ? count[b] + 1 : 0;
            if (count[b] < 3) continue;                    // about 24 ms of the same answer
            count[b] = 0;
            stable ^= 1 << b;
            usb_printf("{\"button\":\"%s\",\"down\":%s}\n", s_name[b], raw ? "true" : "false");
            if (raw) {
                t_down[b] = t;
                if (b == B_VOL_UP || b == B_VOL_DN) {      // volume acts at once and repeats
                    act(b);
                    repeat = t + 500;
                }
            } else if (b >= B_HOME && !combo && !(b == B_POWER && t - t_down[b] > 1000)) {
                act(b);                                    // the rest act on release
            }
        }
        if ((stable & 3) && t >= repeat) {
            act(stable & 1 ? B_VOL_UP : B_VOL_DN);
            repeat = t + 120;
        }
        if ((stable & (1 << B_BACK)) && (stable & (1 << B_ENTER))) {
            if (!both) both = t;
            combo = true;
            if (both > 0 && t - both >= 3000) {
                buttons_set_android_mode(!s_android);
                both = -1;                                 // once per hold
            }
        } else if (!(stable & (1 << B_BACK | 1 << B_ENTER))) {
            both = 0;
            combo = false;
        }
        if ((stable & (1 << B_POWER)) && t - t_down[B_POWER] >= 2000) board_sleep();
    }
}

void buttons_start(void)
{
    nvs_handle_t h;
    uint8_t v = 0;
    if (nvs_open("aurora", NVS_READONLY, &h) == ESP_OK) {
        nvs_get_u8(h, "android", &v);
        nvs_close(h);
    }
    s_android = v;
    gpio_config_t c = {.pin_bit_mask = 1ULL << PIN_BTN_POWER, .mode = GPIO_MODE_INPUT, .pull_up_en = GPIO_PULLUP_ENABLE};
    gpio_config(&c);
    xTaskCreate(buttons_task, "buttons", 4096, NULL, 7, NULL);
}
