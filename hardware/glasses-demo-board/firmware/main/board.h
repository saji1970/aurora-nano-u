// Pin map and shared services of the Aurora glasses demo board, rev A.
// Keep in step with ../../design.py.
#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "driver/i2c_master.h"
#include "esp_err.h"

// ---- ESP32-S3 pins ----
#define PIN_BTN_POWER   0
#define PIN_PROJ_CS     4
#define PIN_PROJ_DC     5
#define PIN_PROJ_PWM    6
#define PIN_SPI_MISO    15
#define PIN_NANO_CS     16
#define PIN_SDA         17
#define PIN_SCL         18
#define PIN_SPI_SCK     45
#define PIN_SPI_MOSI    46
#define PIN_CAM_D0      44
#define PIN_CAM_D1      2
#define PIN_CAM_D2      1
#define PIN_CAM_D3      43
#define PIN_CAM_D4      42
#define PIN_CAM_D5      40
#define PIN_CAM_D6      39
#define PIN_CAM_D7      47
#define PIN_CAM_XCLK    38
#define PIN_CAM_PCLK    41
#define PIN_CAM_HREF    48
#define PIN_CAM_VSYNC   21

// ---- TCA9555 expander, bit numbers (P00..P07 = 0..7, P10..P17 = 8..15) ----
enum {
    X_VOL_UP = 0, X_VOL_DN, X_HOME, X_BACK, X_ENTER,        // in, low = pressed
    X_TOUCH_ON, X_CAM_3V3, X_IMU_3V3, X_LID_3V3, X_PROJ_3V3, // in, high = powered
    X_CAM_EN, X_NANO_EN, X_NANO_RST_N, X_NANO_IRQ, X_PROJ_EN, X_PROJ_RST,
};

// ---- I2C branches behind the TCA9546A ----
typedef enum { BRANCH_CAMERA = 0, BRANCH_IMU, BRANCH_LIDAR, BRANCH_PROJECTOR, BRANCH_NONE = 0xFF } branch_t;

esp_err_t board_init(void);
void      board_all_off(void);                       // every switched supply off
esp_err_t board_inputs(uint16_t *bits);              // read all 16 expander pins
bool      board_on(int bit);                         // last value read of one expander input
esp_err_t board_out(int bit, bool high);

// Take the I2C bus with one branch connected; give it back when done.
// Fails, without connecting it, if that branch's part has no power.
esp_err_t branch_take(branch_t b);
void      branch_give(void);
esp_err_t i2c_add(uint8_t addr, uint32_t hz, i2c_master_dev_handle_t *dev);

// SPI2, shared by the display header and the Aurora-Nano-U
esp_err_t board_spi_init(void);

// ---- modules ----
typedef struct { float ax, ay, az, gx, gy, gz; bool ok; } imu_sample_t;   // g, degrees/s
typedef struct { int16_t mm[64]; bool ok; uint32_t frame; } lidar_frame_t; // -1 = no reading

void touchpad_start(void);
void touchpad_print(char *buf, size_t n);            // raw channel deltas, for tuning
void buttons_start(void);
bool buttons_android_mode(void);
void buttons_set_android_mode(bool on);
void camera_start(void);
bool camera_running(void);
void camera_off(void);
void imu_start(void);
imu_sample_t imu_get(void);
void lidar_start(void);
void lidar_get(lidar_frame_t *out);
void projector_start(void);
void projector_text(int line, const char *text);     // needs a small SPI display
void projector_brightness(int percent);
void projector_off(void);
void nano_start(void);
const char *nano_status(void);
void board_sleep(void);                              // returns only by restarting

// ---- USB ----
void usb_start(void);
void usb_stop(void);
void usb_mouse(uint8_t buttons, int dx, int dy, int wheel);
void usb_key(uint8_t keycode);                       // press and release
void usb_consumer(uint16_t usage);                   // press and release
void usb_printf(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
