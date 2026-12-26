// Projector header J5: power, brightness, and text on a small SPI display.
//
// The ESP32-S3 has no HDMI or MIPI output, so it can't send video to a
// waveguide projector. What it does for one is switch its 5 V and set its
// brightness; the picture comes from the laptop, by HDMI, into the projector's
// own driver board. On a small ST7789 display (240 x 240, SPI) it can also draw
// a text HUD by itself.
#include <string.h>
#include "board.h"
#include "driver/ledc.h"
#include "driver/spi_master.h"
#include "esp_heap_caps.h"
#include "esp_lcd_panel_io.h"
#include "esp_lcd_panel_ops.h"
#include "esp_lcd_panel_vendor.h"
#include "font5x7.h"
#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"
#include "freertos/task.h"

#define LCD_W   240
#define LCD_H   240
#define SCALE   3
#define CELL_W  (6 * SCALE)
#define CELL_H  (8 * SCALE)
#define LINES   (LCD_H / CELL_H)
#define CHARS   (LCD_W / CELL_W)
#define GREEN   0xE007          // 0x07E0 with its bytes swapped, as the display wants them

static esp_lcd_panel_handle_t s_panel;
static esp_lcd_panel_io_handle_t s_io;
static uint16_t *s_line;
static char s_text[LINES][CHARS + 1];
static volatile uint32_t s_dirty;
static SemaphoreHandle_t s_done;

static bool sent(esp_lcd_panel_io_handle_t io, esp_lcd_panel_io_event_data_t *e, void *ctx)
{
    (void)io; (void)e; (void)ctx;
    BaseType_t woke = pdFALSE;
    xSemaphoreGiveFromISR(s_done, &woke);
    return woke;
}

static void draw_line(int n)
{
    memset(s_line, 0, LCD_W * CELL_H * 2);
    for (int c = 0; c < CHARS && s_text[n][c]; c++) {
        char ch = s_text[n][c];
        if (ch >= 'a' && ch <= 'z') ch -= 32;
        if (ch < 32 || ch > 95) ch = '?';
        for (int x = 0; x < 5 * SCALE; x++)
            for (int y = 0; y < 7 * SCALE; y++)
                if (FONT5X7[ch - 32][x / SCALE] >> (y / SCALE) & 1) s_line[y * LCD_W + c * CELL_W + x] = GREEN;
    }
    xSemaphoreTake(s_done, 0);
    if (esp_lcd_panel_draw_bitmap(s_panel, 0, n * CELL_H, LCD_W, (n + 1) * CELL_H, s_line) == ESP_OK)
        xSemaphoreTake(s_done, pdMS_TO_TICKS(200));
}

void projector_text(int line, const char *text)
{
    if (line < 0 || line >= LINES || !strncmp(s_text[line], text, CHARS)) return;
    strlcpy(s_text[line], text, sizeof s_text[line]);
    __atomic_fetch_or(&s_dirty, 1u << line, __ATOMIC_RELAXED);
}

void projector_brightness(int percent)
{
    percent = percent < 0 ? 0 : percent > 100 ? 100 : percent;
    ledc_set_duty(LEDC_LOW_SPEED_MODE, LEDC_CHANNEL_1, percent * 1023 / 100);
    ledc_update_duty(LEDC_LOW_SPEED_MODE, LEDC_CHANNEL_1);
}

static void panel_up(void)
{
    board_out(X_PROJ_RST, false);
    vTaskDelay(pdMS_TO_TICKS(20));
    board_out(X_PROJ_RST, true);
    vTaskDelay(pdMS_TO_TICKS(120));
    esp_lcd_panel_reset(s_panel);
    esp_lcd_panel_init(s_panel);
    esp_lcd_panel_invert_color(s_panel, true);
    esp_lcd_panel_disp_on_off(s_panel, true);
    s_dirty = (1u << LINES) - 1;
}

void projector_off(void)
{
    projector_brightness(0);
    board_out(X_PROJ_EN, false);
}

static void projector_task(void *arg)
{
    (void)arg;
    bool up = false;
    board_out(X_PROJ_EN, true);                        // power flows only with the PROJECTOR jumper on
    for (;; vTaskDelay(pdMS_TO_TICKS(50))) {
        if (!board_on(X_PROJ_3V3)) {
            if (up) projector_brightness(0);
            up = false;
            continue;
        }
        if (!up) {
            panel_up();
            projector_brightness(60);
            up = true;
        }
        uint32_t d = __atomic_exchange_n(&s_dirty, 0, __ATOMIC_RELAXED);
        for (int i = 0; i < LINES; i++)
            if (d >> i & 1) draw_line(i);
    }
}

void projector_start(void)
{
    ledc_timer_config_t t = {.speed_mode = LEDC_LOW_SPEED_MODE, .duty_resolution = LEDC_TIMER_10_BIT,
                             .timer_num = LEDC_TIMER_1, .freq_hz = 20000, .clk_cfg = LEDC_AUTO_CLK};
    ledc_channel_config_t c = {.gpio_num = PIN_PROJ_PWM, .speed_mode = LEDC_LOW_SPEED_MODE,
                               .channel = LEDC_CHANNEL_1, .timer_sel = LEDC_TIMER_1};
    ESP_ERROR_CHECK(ledc_timer_config(&t));
    ESP_ERROR_CHECK(ledc_channel_config(&c));

    s_done = xSemaphoreCreateBinary();
    s_line = heap_caps_malloc(LCD_W * CELL_H * 2, MALLOC_CAP_DMA);
    esp_lcd_panel_io_spi_config_t io = {
        .cs_gpio_num = PIN_PROJ_CS, .dc_gpio_num = PIN_PROJ_DC, .spi_mode = 0, .pclk_hz = 20000000,
        .trans_queue_depth = 4, .lcd_cmd_bits = 8, .lcd_param_bits = 8, .on_color_trans_done = sent,
    };
    ESP_ERROR_CHECK(esp_lcd_new_panel_io_spi((esp_lcd_spi_bus_handle_t)SPI2_HOST, &io, &s_io));
    esp_lcd_panel_dev_config_t p = {.reset_gpio_num = -1, .rgb_ele_order = LCD_RGB_ELEMENT_ORDER_RGB, .bits_per_pixel = 16};
    ESP_ERROR_CHECK(esp_lcd_new_panel_st7789(s_io, &p, &s_panel));
    xTaskCreate(projector_task, "projector", 4096, NULL, 3, NULL);
}
