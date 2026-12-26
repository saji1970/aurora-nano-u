// Aurora-Nano-U: checks that the chip, or its daughter board, answers.
// SPI mode 0, commands 0x02 write and 0x0B read, ID register 0x0F0F = 0xA5
// (tapeout/ihp-open-silicon/IHP__TPU4572/doc/Datasheet.md).
#include "board.h"
#include "driver/spi_master.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"

static spi_device_handle_t s_dev;
static const char *volatile s_status = "not fitted";

const char *nano_status(void) { return s_status; }

static esp_err_t rd(uint16_t addr, uint8_t *v)
{
    uint8_t tx[5] = {0x0B, addr >> 8, addr & 0xFF, 0, 0}, rx[5] = {0};
    spi_transaction_t t = {.length = 40, .tx_buffer = tx, .rx_buffer = rx};
    esp_err_t e = spi_device_transmit(s_dev, &t);
    *v = rx[4];
    return e;
}

static esp_err_t wr(uint16_t addr, uint8_t v)
{
    uint8_t tx[4] = {0x02, addr >> 8, addr & 0xFF, v};
    spi_transaction_t t = {.length = 32, .tx_buffer = tx};
    return spi_device_transmit(s_dev, &t);
}

static void nano_task(void *arg)
{
    (void)arg;
    board_out(X_NANO_RST_N, false);
    board_out(X_NANO_EN, true);
    vTaskDelay(pdMS_TO_TICKS(50));
    board_out(X_NANO_RST_N, true);
    vTaskDelay(pdMS_TO_TICKS(10));
    uint8_t id = 0, back = 0;
    rd(0x0F0F, &id);
    if (id == 0xA5) {
        wr(0x0800, 0x5A);                              // one byte of its input memory
        rd(0x0800, &back);
        s_status = back == 0x5A ? "answering" : "answers, but memory check failed";
    } else {                                           // nothing there: leave it unpowered
        board_out(X_NANO_RST_N, false);
        board_out(X_NANO_EN, false);
    }
    vTaskDelete(NULL);
}

void nano_start(void)
{
    spi_device_interface_config_t c = {
        .clock_speed_hz = 2000000, .mode = 0, .spics_io_num = PIN_NANO_CS, .queue_size = 1,
    };
    ESP_ERROR_CHECK(spi_bus_add_device(SPI2_HOST, &c, &s_dev));
    xTaskCreate(nano_task, "nano", 3072, NULL, 3, NULL);
}
