// Supplies, jumper sensing, I2C branches and the shared SPI bus.
#include "board.h"
#include "driver/spi_master.h"
#include "esp_check.h"
#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"

#define ADDR_EXPANDER 0x20
#define ADDR_MUX      0x70

static i2c_master_bus_handle_t s_bus;
static i2c_master_dev_handle_t s_exp, s_mux;
static SemaphoreHandle_t s_lock;     // recursive: one user of the I2C bus at a time
static uint16_t s_out;
static volatile uint16_t s_in;

static esp_err_t exp_write16(uint8_t reg, uint16_t v)
{
    uint8_t b[3] = {reg, v & 0xFF, v >> 8};
    return i2c_master_transmit(s_exp, b, sizeof b, 20);
}

esp_err_t i2c_add(uint8_t addr, uint32_t hz, i2c_master_dev_handle_t *dev)
{
    i2c_device_config_t c = {.dev_addr_length = I2C_ADDR_BIT_LEN_7, .device_address = addr, .scl_speed_hz = hz};
    return i2c_master_bus_add_device(s_bus, &c, dev);
}

esp_err_t board_inputs(uint16_t *bits)
{
    uint8_t reg = 0, v[2];
    xSemaphoreTakeRecursive(s_lock, portMAX_DELAY);
    esp_err_t e = i2c_master_transmit_receive(s_exp, &reg, 1, v, 2, 20);
    xSemaphoreGiveRecursive(s_lock);
    if (e == ESP_OK) {
        s_in = v[0] | v[1] << 8;
        if (bits) *bits = s_in;
    }
    return e;
}

bool board_on(int bit) { return s_in >> bit & 1; }

esp_err_t board_out(int bit, bool high)
{
    xSemaphoreTakeRecursive(s_lock, portMAX_DELAY);
    s_out = high ? s_out | 1 << bit : s_out & ~(1 << bit);
    esp_err_t e = exp_write16(0x02, s_out);
    xSemaphoreGiveRecursive(s_lock);
    return e;
}

void board_all_off(void)
{
    xSemaphoreTakeRecursive(s_lock, portMAX_DELAY);
    s_out = 0;
    exp_write16(0x02, s_out);
    xSemaphoreGiveRecursive(s_lock);
}

esp_err_t branch_take(branch_t b)
{
    static const uint8_t sense[4] = {X_CAM_3V3, X_IMU_3V3, X_LID_3V3, X_PROJ_3V3};
    xSemaphoreTakeRecursive(s_lock, portMAX_DELAY);
    esp_err_t e = board_inputs(NULL);
    // An unpowered part would pull the whole bus down through its own pins.
    if (e == ESP_OK && !board_on(sense[b])) e = ESP_ERR_INVALID_STATE;
    if (e == ESP_OK) {
        uint8_t m = 1 << b;
        e = i2c_master_transmit(s_mux, &m, 1, 20);
    }
    if (e != ESP_OK) xSemaphoreGiveRecursive(s_lock);
    return e;
}

void branch_give(void)
{
    uint8_t m = 0;
    i2c_master_transmit(s_mux, &m, 1, 20);
    xSemaphoreGiveRecursive(s_lock);
}

esp_err_t board_init(void)
{
    s_lock = xSemaphoreCreateRecursiveMutex();
    i2c_master_bus_config_t c = {
        .i2c_port = I2C_NUM_0, .sda_io_num = PIN_SDA, .scl_io_num = PIN_SCL,
        .clk_source = I2C_CLK_SRC_DEFAULT, .glitch_ignore_cnt = 7,
    };
    ESP_RETURN_ON_ERROR(i2c_new_master_bus(&c, &s_bus), "board", "i2c");
    ESP_RETURN_ON_ERROR(i2c_add(ADDR_EXPANDER, 400000, &s_exp), "board", "expander");
    ESP_RETURN_ON_ERROR(i2c_add(ADDR_MUX, 400000, &s_mux), "board", "mux");
    s_out = 0;
    ESP_RETURN_ON_ERROR(exp_write16(0x02, s_out), "board", "outputs");
    const uint16_t outputs = 1 << X_CAM_EN | 1 << X_NANO_EN | 1 << X_NANO_RST_N | 1 << X_PROJ_EN | 1 << X_PROJ_RST;
    ESP_RETURN_ON_ERROR(exp_write16(0x06, (uint16_t)~outputs), "board", "directions");
    return board_inputs(NULL);
}

esp_err_t board_spi_init(void)
{
    spi_bus_config_t c = {
        .mosi_io_num = PIN_SPI_MOSI, .miso_io_num = PIN_SPI_MISO, .sclk_io_num = PIN_SPI_SCK,
        .quadwp_io_num = -1, .quadhd_io_num = -1, .max_transfer_sz = 8192,
    };
    return spi_bus_initialize(SPI2_HOST, &c, SPI_DMA_CH_AUTO);
}
