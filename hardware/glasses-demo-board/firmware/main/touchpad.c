// Touchpad: 3 rows and 6 columns of copper read by the ESP32-S3's own touch
// inputs, turned into a mouse.
//   slide = move, tap = click, tap then slide = drag, long press = right click
// Rows and columns are each read as one number, so the pad follows one finger;
// scrolling is a slide along the right-hand edge.
#include <math.h>
#include <stdio.h>
#include "board.h"
#include "driver/touch_sens.h"
#include "esp_timer.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"

#define ROWS 3
#define COLS 6
#define N    (ROWS + COLS)
// Touch channel n is GPIO n. Order: rows top to bottom, then columns left to right.
static const int s_chan[N] = {3, 8, 7, 9, 10, 11, 12, 13, 14};

#define PAD_W_MM 56.0f
#define PAD_H_MM 26.0f
#define TOUCH_ON_FRACTION   0.008f   // rise of the strongest row and column that counts as a finger
#define TOUCH_OFF_FRACTION  0.005f
#define SPEED      14.0f             // cursor steps per millimetre
#define TAP_MS     200
#define DRAG_MS    250
#define LONG_MS    700
#define SLOP_MM    1.5f
#define EDGE_MM    6.0f              // scroll strip
#define SCROLL_MM  2.5f

static touch_sensor_handle_t s_sens;
static touch_channel_handle_t s_ch[N];
static float s_base[N];
static volatile float s_delta[N];

static bool scan(void)
{
    for (int i = 0; i < N; i++) {
        uint32_t v = 0;
        if (touch_channel_read_data(s_ch[i], TOUCH_CHAN_DATA_TYPE_SMOOTH, &v) != ESP_OK || v == 0) return false;
        if (s_base[i] == 0) s_base[i] = v;
        s_delta[i] = (v - s_base[i]) / s_base[i];
    }
    return true;
}

// Position in 0..n (electrode widths) from the signal-weighted average.
static float centre(int first, int n, float *peak)
{
    float sum = 0, pos = 0, best = 0;
    for (int i = 0; i < n; i++) {
        float d = s_delta[first + i];
        if (d < 0) d = 0;
        if (d > best) best = d;
    }
    for (int i = 0; i < n; i++) {
        float d = s_delta[first + i] - 0.15f * best;      // drop the far, noisy electrodes
        if (d <= 0) continue;
        sum += d;
        pos += d * (i + 0.5f);
    }
    *peak = best;
    return sum > 0 ? pos / sum : 0;
}

static void touch_task(void *arg)
{
    (void)arg;
    bool down = false, dragging = false, moved = false, long_done = false, scrolling = false, was_tap = false;
    float x = 0, y = 0, x0 = 0, y0 = 0, fx = 0, fy = 0, wheel = 0;
    int64_t t_down = 0, t_tap = 0;
    int settle = 0;
    for (;; vTaskDelay(pdMS_TO_TICKS(8))) {
        if (!board_on(X_TOUCH_ON) || !scan()) {            // TOUCH jumper off
            if (dragging) usb_mouse(0, 0, 0, 0);
            down = dragging = false;
            for (int i = 0; i < N; i++) s_base[i] = 0;
            continue;
        }
        float pr, pc;
        float ny = centre(0, ROWS, &pr) * PAD_H_MM / ROWS, nx = centre(ROWS, COLS, &pc) * PAD_W_MM / COLS;
        float peak = fminf(pr, pc), limit = down ? TOUCH_OFF_FRACTION : TOUCH_ON_FRACTION;
        bool touch = peak > limit;
        int64_t t = esp_timer_get_time() / 1000;

        if (!touch) {                                      // follow slow drift while nothing is there
            for (int i = 0; i < N; i++) s_base[i] *= 1 + s_delta[i] * (s_delta[i] < 0 ? 0.05f : 0.005f);
        }
        if (touch && !down) {
            down = true;
            moved = long_done = false;
            t_down = t;
            settle = 2;                                    // first readings are still rising
            wheel = fx = fy = 0;
            scrolling = nx > PAD_W_MM - EDGE_MM;
            if (was_tap && t - t_tap < DRAG_MS) {
                dragging = true;
                usb_mouse(1, 0, 0, 0);
            }
            was_tap = false;
        } else if (touch) {
            if (settle && --settle >= 0) {
                x = x0 = nx;
                y = y0 = ny;
                continue;
            }
            nx = x + 0.5f * (nx - x);
            ny = y + 0.5f * (ny - y);
            float dx = nx - x, dy = ny - y;
            x = nx;
            y = ny;
            if (!moved && hypotf(x - x0, y - y0) > SLOP_MM) moved = true;
            if (!moved) {
                if (!dragging && !long_done && t - t_down > LONG_MS) {
                    long_done = true;
                    usb_mouse(2, 0, 0, 0);
                    usb_mouse(0, 0, 0, 0);
                }
                continue;
            }
            if (long_done) continue;
            if (scrolling && !dragging) {
                wheel += dy;
                int s = wheel / SCROLL_MM;
                if (s) usb_mouse(0, 0, 0, -s);
                wheel -= s * SCROLL_MM;
                continue;
            }
            fx += dx * SPEED;
            fy += dy * SPEED;
            int ix = fx, iy = fy;
            fx -= ix;
            fy -= iy;
            if (ix || iy) usb_mouse(dragging, ix, iy, 0);
        } else if (down) {
            down = false;
            if (dragging) {
                dragging = false;
                usb_mouse(0, 0, 0, 0);
            } else if (!moved && !long_done && t - t_down < TAP_MS + 50) {
                usb_mouse(1, 0, 0, 0);
                usb_mouse(0, 0, 0, 0);
                was_tap = true;
                t_tap = t;
            }
        }
    }
}

void touchpad_print(char *buf, size_t n)
{
    size_t k = 0;
    for (int i = 0; i < N && k < n; i++)
        k += snprintf(buf + k, n - k, "%s%.1f", i ? "," : "", s_delta[i] * 1000);
}

void touchpad_start(void)
{
    touch_sensor_sample_config_t sample =
        TOUCH_SENSOR_V2_DEFAULT_SAMPLE_CONFIG(500, TOUCH_VOLT_LIM_L_0V5, TOUCH_VOLT_LIM_H_2V2);
    touch_sensor_config_t cfg = TOUCH_SENSOR_DEFAULT_BASIC_CONFIG(1, &sample);
    ESP_ERROR_CHECK(touch_sensor_new_controller(&cfg, &s_sens));
    touch_channel_config_t ch = {
        .active_thresh = {2000}, .charge_speed = TOUCH_CHARGE_SPEED_7, .init_charge_volt = TOUCH_INIT_CHARGE_VOLT_DEFAULT,
    };
    for (int i = 0; i < N; i++) ESP_ERROR_CHECK(touch_sensor_new_channel(s_sens, s_chan[i], &ch, &s_ch[i]));
    touch_sensor_filter_config_t f = TOUCH_SENSOR_DEFAULT_FILTER_CONFIG();
    ESP_ERROR_CHECK(touch_sensor_config_filter(s_sens, &f));
    ESP_ERROR_CHECK(touch_sensor_enable(s_sens));
    ESP_ERROR_CHECK(touch_sensor_start_continuous_scanning(s_sens));
    vTaskDelay(pdMS_TO_TICKS(200));
    xTaskCreate(touch_task, "touchpad", 4096, NULL, 6, NULL);
}
