// USB: one cable, three devices, no driver to install.
//   webcam (UVC, MJPEG 640 x 480), mouse + keyboard + media keys (HID),
//   serial port (CDC) for the gyro, lidar and button readings.
// The ESP32-S3 has five IN endpoints and this uses all of them:
// control, video, HID, serial notify, serial data.
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include "board.h"
#include "esp_mac.h"
#include "esp_private/usb_phy.h"
#include "freertos/FreeRTOS.h"
#include "freertos/queue.h"
#include "freertos/semphr.h"
#include "freertos/task.h"
#include "tusb.h"
#include "usb_desc.h"

enum { REPORT_MOUSE = 1, REPORT_KEYBOARD, REPORT_CONSUMER };

static const uint8_t s_hid_report[] = {
    TUD_HID_REPORT_DESC_MOUSE(HID_REPORT_ID(REPORT_MOUSE)),
    TUD_HID_REPORT_DESC_KEYBOARD(HID_REPORT_ID(REPORT_KEYBOARD)),
    TUD_HID_REPORT_DESC_CONSUMER(HID_REPORT_ID(REPORT_CONSUMER)),
};

static const tusb_desc_device_t s_device = {
    .bLength = sizeof(tusb_desc_device_t), .bDescriptorType = TUSB_DESC_DEVICE, .bcdUSB = 0x0200,
    .bDeviceClass = TUSB_CLASS_MISC, .bDeviceSubClass = MISC_SUBCLASS_COMMON, .bDeviceProtocol = MISC_PROTOCOL_IAD,
    .bMaxPacketSize0 = CFG_TUD_ENDPOINT0_SIZE,
    .idVendor = 0x303A, .idProduct = 0x4011,   // Espressif's development ID: replace before selling anything
    .bcdDevice = 0x0100, .iManufacturer = 1, .iProduct = 2, .iSerialNumber = 3, .bNumConfigurations = 1,
};

#define CONFIG_LEN (TUD_CONFIG_DESC_LEN + CAMERA_DESC_LEN + TUD_HID_DESC_LEN + TUD_CDC_DESC_LEN)
static const uint8_t s_config[] = {
    TUD_CONFIG_DESCRIPTOR(1, ITF_COUNT, 0, CONFIG_LEN, 0, 500),
    CAMERA_DESCRIPTOR(4, EP_VIDEO_IN, CAM_W, CAM_H, CAM_FPS, CFG_TUD_VIDEO_STREAMING_EP_BUFSIZE),
    TUD_HID_DESCRIPTOR(ITF_HID, 5, HID_ITF_PROTOCOL_NONE, sizeof(s_hid_report), EP_HID_IN, CFG_TUD_HID_EP_BUFSIZE, 5),
    TUD_CDC_DESCRIPTOR(ITF_CDC, 6, EP_CDC_NOTIF, 8, EP_CDC_OUT, EP_CDC_IN, 64),
};
_Static_assert(sizeof(s_config) == CONFIG_LEN, "USB descriptor length");

const uint8_t *tud_descriptor_device_cb(void) { return (const uint8_t *)&s_device; }
const uint8_t *tud_descriptor_configuration_cb(uint8_t index) { (void)index; return s_config; }
const uint8_t *tud_hid_descriptor_report_cb(uint8_t itf) { (void)itf; return s_hid_report; }

const uint16_t *tud_descriptor_string_cb(uint8_t index, uint16_t langid)
{
    (void)langid;
    static const char *const names[] = {
        NULL, "Aurora", "Aurora Demo Board", NULL, "Aurora Camera", "Aurora Touchpad and Buttons", "Aurora Sensors",
    };
    static uint16_t out[33];
    char serial[13];
    const char *s;
    if (index == 0) {
        out[0] = TUSB_DESC_STRING << 8 | 4;
        out[1] = 0x0409;
        return out;
    }
    if (index >= TU_ARRAY_SIZE(names)) return NULL;
    s = names[index];
    if (index == 3) {
        uint8_t mac[6];
        esp_efuse_mac_get_default(mac);
        snprintf(serial, sizeof serial, "%02X%02X%02X%02X%02X%02X", mac[0], mac[1], mac[2], mac[3], mac[4], mac[5]);
        s = serial;
    }
    size_t n = strlen(s);
    if (n > 32) n = 32;
    for (size_t i = 0; i < n; i++) out[1 + i] = s[i];
    out[0] = TUSB_DESC_STRING << 8 | (2 * n + 2);
    return out;
}

// ---- mouse, keyboard, media keys ----
typedef struct { uint8_t id, len; uint8_t data[8]; } hid_msg_t;
static QueueHandle_t s_hid_q;
static SemaphoreHandle_t s_cdc_lock;

uint16_t tud_hid_get_report_cb(uint8_t i, uint8_t id, hid_report_type_t t, uint8_t *b, uint16_t n)
{
    (void)i; (void)id; (void)t; (void)b; (void)n;
    return 0;
}
void tud_hid_set_report_cb(uint8_t i, uint8_t id, hid_report_type_t t, const uint8_t *b, uint16_t n)
{
    (void)i; (void)id; (void)t; (void)b; (void)n;
}

static void hid_task(void *arg)
{
    (void)arg;
    hid_msg_t m;
    for (;;) {
        xQueueReceive(s_hid_q, &m, portMAX_DELAY);
        // Wait for the previous report to leave, but never for a laptop that has gone.
        for (int i = 0; i < 100 && !tud_hid_ready(); i++) vTaskDelay(1);
        if (tud_hid_ready()) tud_hid_report(m.id, m.data, m.len);
    }
}

static void hid_send(uint8_t id, const void *data, uint8_t len)
{
    hid_msg_t m = {.id = id, .len = len};
    memcpy(m.data, data, len);
    xQueueSend(s_hid_q, &m, pdMS_TO_TICKS(50));
}

static int8_t clamp8(int v) { return v > 127 ? 127 : v < -127 ? -127 : v; }

void usb_mouse(uint8_t buttons, int dx, int dy, int wheel)
{
    hid_mouse_report_t r = {.buttons = buttons, .x = clamp8(dx), .y = clamp8(dy), .wheel = clamp8(wheel)};
    hid_send(REPORT_MOUSE, &r, sizeof r);
}

void usb_key(uint8_t keycode)
{
    hid_keyboard_report_t r = {.keycode = {keycode}};
    hid_send(REPORT_KEYBOARD, &r, sizeof r);
    memset(&r, 0, sizeof r);
    hid_send(REPORT_KEYBOARD, &r, sizeof r);
}

void usb_consumer(uint16_t usage)
{
    hid_send(REPORT_CONSUMER, &usage, 2);
    usage = 0;
    hid_send(REPORT_CONSUMER, &usage, 2);
}

// ---- serial port ----
void usb_printf(const char *fmt, ...)
{
    static char buf[768];
    if (!tud_cdc_connected()) return;          // nobody is listening
    xSemaphoreTake(s_cdc_lock, portMAX_DELAY);
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(buf, sizeof buf, fmt, ap);
    va_end(ap);
    if (n >= (int)sizeof buf) n = sizeof buf - 1;
    if (tud_cdc_write_available() >= (uint32_t)n) {   // whole lines only
        tud_cdc_write(buf, n);
        tud_cdc_write_flush();
    }
    xSemaphoreGive(s_cdc_lock);
}

static usb_phy_handle_t s_phy;

static void usb_task(void *arg)
{
    (void)arg;
    for (;;) tud_task();
}

void usb_start(void)
{
    s_hid_q = xQueueCreate(32, sizeof(hid_msg_t));
    s_cdc_lock = xSemaphoreCreateMutex();
    usb_phy_config_t c = {.controller = USB_PHY_CTRL_OTG, .otg_mode = USB_OTG_MODE_DEVICE, .target = USB_PHY_TARGET_INT};
    ESP_ERROR_CHECK(usb_new_phy(&c, &s_phy));
    tusb_init();
    xTaskCreatePinnedToCore(usb_task, "usb", 4096, NULL, 10, NULL, 0);
    xTaskCreate(hid_task, "hid", 3072, NULL, 8, NULL);
}

void usb_stop(void)
{
    tud_disconnect();
    vTaskDelay(pdMS_TO_TICKS(50));
}
