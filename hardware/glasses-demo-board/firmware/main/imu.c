// LSM6DSV16X gyro and accelerometer.
#include "board.h"
#include "esp_check.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"

static i2c_master_dev_handle_t s_dev;
static imu_sample_t s_last;
static portMUX_TYPE s_mux = portMUX_INITIALIZER_UNLOCKED;

static esp_err_t wr(uint8_t reg, uint8_t v)
{
    uint8_t b[2] = {reg, v};
    return i2c_master_transmit(s_dev, b, 2, 20);
}

static esp_err_t setup(void)
{
    uint8_t reg = 0x0F, id = 0;                        // WHO_AM_I
    ESP_RETURN_ON_ERROR(i2c_master_transmit_receive(s_dev, &reg, 1, &id, 1, 20), "imu", "id");
    if (id != 0x70) return ESP_ERR_NOT_FOUND;
    ESP_RETURN_ON_ERROR(wr(0x12, 0x44), "imu", "ctrl3");  // whole samples only, auto-increment
    ESP_RETURN_ON_ERROR(wr(0x15, 0x02), "imu", "ctrl6");  // gyro +-500 degrees/s
    ESP_RETURN_ON_ERROR(wr(0x17, 0x01), "imu", "ctrl8");  // accelerometer +-4 g
    ESP_RETURN_ON_ERROR(wr(0x10, 0x06), "imu", "ctrl1");  // accelerometer 120 Hz
    return wr(0x11, 0x06);                                // gyro 120 Hz
}

static void imu_task(void *arg)
{
    (void)arg;
    bool ready = false;
    for (;;) {
        imu_sample_t s = {0};
        if (branch_take(BRANCH_IMU) == ESP_OK) {       // fails while the GYRO jumper is off
            if (!ready) ready = setup() == ESP_OK;
            uint8_t reg = 0x22, b[12];
            if (ready && i2c_master_transmit_receive(s_dev, &reg, 1, b, 12, 20) == ESP_OK) {
                int16_t v[6];
                for (int i = 0; i < 6; i++) v[i] = b[2 * i] | b[2 * i + 1] << 8;
                s = (imu_sample_t){.gx = v[0] * 0.0175f, .gy = v[1] * 0.0175f, .gz = v[2] * 0.0175f,
                                   .ax = v[3] * 0.000122f, .ay = v[4] * 0.000122f, .az = v[5] * 0.000122f, .ok = true};
            } else {
                ready = false;
            }
            branch_give();
        } else {
            ready = false;
        }
        portENTER_CRITICAL(&s_mux);
        s_last = s;
        portEXIT_CRITICAL(&s_mux);
        vTaskDelay(pdMS_TO_TICKS(s.ok ? 20 : 500));
    }
}

imu_sample_t imu_get(void)
{
    portENTER_CRITICAL(&s_mux);
    imu_sample_t s = s_last;
    portEXIT_CRITICAL(&s_mux);
    return s;
}

void imu_start(void)
{
    ESP_ERROR_CHECK(i2c_add(0x6A, 400000, &s_dev));
    xTaskCreate(imu_task, "imu", 3072, NULL, 5, NULL);
}
