// TinyUSB set-up for the Aurora demo board: webcam + mouse/keyboard + serial.
#pragma once

#define CFG_TUSB_RHPORT0_MODE       (OPT_MODE_DEVICE | OPT_MODE_FULL_SPEED)
#define CFG_TUSB_OS                 OPT_OS_FREERTOS
#define CFG_TUSB_OS_INC_PATH        freertos/
#define CFG_TUSB_DEBUG              0
#define CFG_TUD_ENABLED             1
#define CFG_TUSB_MEM_SECTION
#define CFG_TUSB_MEM_ALIGN          __attribute__((aligned(4)))
#define CFG_TUD_ENDPOINT0_SIZE      64

#define CFG_TUD_HID                 1
#define CFG_TUD_HID_EP_BUFSIZE      16

#define CFG_TUD_CDC                 1
#define CFG_TUD_CDC_RX_BUFSIZE      256
#define CFG_TUD_CDC_TX_BUFSIZE      2048

// The ESP32-S3 has 1 KB of USB buffer memory for all endpoints together, so
// the camera gets 448 bytes per millisecond (448 KB/s), not the 1023 maximum.
#define CFG_TUD_VIDEO               1
#define CFG_TUD_VIDEO_STREAMING     1
#define CFG_TUD_VIDEO_STREAMING_EP_BUFSIZE  448
#define CFG_TUD_VIDEO_STREAMING_BULK        0
