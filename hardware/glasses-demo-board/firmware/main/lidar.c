// VL53L5CX: distance in 8 x 8 zones, up to 4 m, about 10 times a second.
// This is a depth grid (64 distances), not a scanning lidar's point cloud.
#include <string.h>
#include "board.h"
#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"
#include "freertos/task.h"
#include "vl53l5cx_api.h"

static VL53L5CX_Configuration s_cfg;
static VL53L5CX_ResultsData s_res;
static lidar_frame_t s_last;
static SemaphoreHandle_t s_lock;
static i2c_master_dev_handle_t s_dev;

// ST's driver reaches the sensor through these two (see platform.c). The bus is
// taken for one block at a time, so the 86 KB start-up load doesn't stall the buttons.
int lidar_i2c_write(uint16_t reg, const uint8_t *data, uint32_t n)
{
    static uint8_t b[2 + 512];
    while (n) {
        uint32_t k = n > 512 ? 512 : n;
        b[0] = reg >> 8;
        b[1] = reg & 0xFF;
        memcpy(b + 2, data, k);
        if (branch_take(BRANCH_LIDAR) != ESP_OK) return 1;
        esp_err_t e = i2c_master_transmit(s_dev, b, k + 2, 100);
        branch_give();
        if (e != ESP_OK) return 1;
        reg += k;
        data += k;
        n -= k;
    }
    return 0;
}

int lidar_i2c_read(uint16_t reg, uint8_t *data, uint32_t n)
{
    uint8_t a[2] = {reg >> 8, reg & 0xFF};
    if (branch_take(BRANCH_LIDAR) != ESP_OK) return 1;
    esp_err_t e = i2c_master_transmit_receive(s_dev, a, 2, data, n, 200);
    branch_give();
    return e != ESP_OK;
}

static bool setup(void)
{
    uint8_t alive = 0;
    s_cfg.platform.address = VL53L5CX_DEFAULT_I2C_ADDRESS;
    if (vl53l5cx_is_alive(&s_cfg, &alive) || !alive) return false;
    if (vl53l5cx_init(&s_cfg)) return false;
    return !vl53l5cx_set_resolution(&s_cfg, VL53L5CX_RESOLUTION_8X8) &&
           !vl53l5cx_set_ranging_frequency_hz(&s_cfg, 10) &&
           !vl53l5cx_start_ranging(&s_cfg);
}

static void set_last(const lidar_frame_t *f)
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    s_last = *f;
    xSemaphoreGive(s_lock);
}

static void lidar_task(void *arg)
{
    (void)arg;
    static lidar_frame_t f;
    for (;;) {
        f.ok = false;
        set_last(&f);
        while (!board_on(X_LID_3V3) || !setup()) vTaskDelay(pdMS_TO_TICKS(1000));   // LIDAR jumper off
        int misses = 0;
        while (misses < 100) {
            uint8_t ready = 0;
            if (vl53l5cx_check_data_ready(&s_cfg, &ready)) break;
            if (!ready) {
                misses++;
                vTaskDelay(pdMS_TO_TICKS(10));
                continue;
            }
            misses = 0;
            if (vl53l5cx_get_ranging_data(&s_cfg, &s_res)) break;
            for (int i = 0; i < 64; i++) {
                uint8_t st = s_res.target_status[VL53L5CX_NB_TARGET_PER_ZONE * i];
                bool good = s_res.nb_target_detected[i] && (st == 5 || st == 6 || st == 9);
                f.mm[i] = good ? s_res.distance_mm[VL53L5CX_NB_TARGET_PER_ZONE * i] : -1;
            }
            f.ok = true;
            f.frame++;
            set_last(&f);
        }
    }
}

void lidar_get(lidar_frame_t *out)
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    *out = s_last;
    xSemaphoreGive(s_lock);
}

void lidar_start(void)
{
    s_lock = xSemaphoreCreateMutex();
    ESP_ERROR_CHECK(i2c_add(VL53L5CX_DEFAULT_I2C_ADDRESS >> 1, 400000, &s_dev));
    xTaskCreate(lidar_task, "lidar", 6144, NULL, 4, NULL);
}
