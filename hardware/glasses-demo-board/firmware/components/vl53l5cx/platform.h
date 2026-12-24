// The hardware side of ST's VL53L5CX driver, for the demo board.
#pragma once
#include <stdint.h>
#include <string.h>

typedef struct { uint16_t address; } VL53L5CX_Platform;

#define VL53L5CX_NB_TARGET_PER_ZONE 1U
#define VL53L5CX_DISABLE_AMBIENT_PER_SPAD
#define VL53L5CX_DISABLE_NB_SPADS_ENABLED
#define VL53L5CX_DISABLE_SIGNAL_PER_SPAD
#define VL53L5CX_DISABLE_RANGE_SIGMA_MM
#define VL53L5CX_DISABLE_REFLECTANCE_PERCENT
#define VL53L5CX_DISABLE_MOTION_INDICATOR

uint8_t RdByte(VL53L5CX_Platform *p, uint16_t reg, uint8_t *value);
uint8_t WrByte(VL53L5CX_Platform *p, uint16_t reg, uint8_t value);
uint8_t RdMulti(VL53L5CX_Platform *p, uint16_t reg, uint8_t *values, uint32_t size);
uint8_t WrMulti(VL53L5CX_Platform *p, uint16_t reg, uint8_t *values, uint32_t size);
void    SwapBuffer(uint8_t *buffer, uint16_t size);
uint8_t WaitMs(VL53L5CX_Platform *p, uint32_t ms);

// Provided by the application (main/lidar.c); 0 = success
int lidar_i2c_write(uint16_t reg, const uint8_t *data, uint32_t n);
int lidar_i2c_read(uint16_t reg, uint8_t *data, uint32_t n);
