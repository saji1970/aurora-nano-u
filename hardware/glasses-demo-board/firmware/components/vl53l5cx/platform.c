#include "platform.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"

uint8_t RdMulti(VL53L5CX_Platform *p, uint16_t reg, uint8_t *v, uint32_t n) { (void)p; return lidar_i2c_read(reg, v, n); }
uint8_t WrMulti(VL53L5CX_Platform *p, uint16_t reg, uint8_t *v, uint32_t n) { (void)p; return lidar_i2c_write(reg, v, n); }
uint8_t RdByte(VL53L5CX_Platform *p, uint16_t reg, uint8_t *v) { return RdMulti(p, reg, v, 1); }
uint8_t WrByte(VL53L5CX_Platform *p, uint16_t reg, uint8_t v) { return WrMulti(p, reg, &v, 1); }

void SwapBuffer(uint8_t *b, uint16_t size)      // each 32-bit word arrives most significant byte first
{
    for (uint32_t i = 0; i + 3 < size; i += 4) {
        uint8_t w[4] = {b[i + 3], b[i + 2], b[i + 1], b[i]};
        memcpy(b + i, w, 4);
    }
}

uint8_t WaitMs(VL53L5CX_Platform *p, uint32_t ms) { (void)p; vTaskDelay(pdMS_TO_TICKS(ms) + 1); return 0; }
