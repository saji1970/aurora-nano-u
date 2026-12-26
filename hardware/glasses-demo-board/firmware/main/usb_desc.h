// USB interface numbers, endpoints and the webcam descriptor.
// CAMERA_DESCRIPTOR follows TinyUSB's video_capture example
// (Copyright (c) 2020 Jerzy Kasenbreg, 2021 Koji Kitayama; MIT license).
#pragma once
#include "tusb.h"

enum { ITF_VC = 0, ITF_VS, ITF_HID, ITF_CDC, ITF_CDC_DATA, ITF_COUNT };
enum { EP_VIDEO_IN = 0x81, EP_HID_IN = 0x82, EP_CDC_NOTIF = 0x83, EP_CDC_IN = 0x84, EP_CDC_OUT = 0x04 };

#define CAM_W    640
#define CAM_H    480
#define CAM_FPS  15

#define ENT_CAMERA  1
#define ENT_OUTPUT  2
#define UVC_CLOCK   27000000

#define CAMERA_FMT_LEN (TUD_VIDEO_DESC_CS_VS_FMT_MJPEG_LEN + TUD_VIDEO_DESC_CS_VS_FRM_MJPEG_CONT_LEN + \
                        TUD_VIDEO_DESC_CS_VS_COLOR_MATCHING_LEN)
#define CAMERA_DESC_LEN (TUD_VIDEO_DESC_IAD_LEN + TUD_VIDEO_DESC_STD_VC_LEN + (TUD_VIDEO_DESC_CS_VC_LEN + 1) + \
                         TUD_VIDEO_DESC_CAMERA_TERM_LEN + TUD_VIDEO_DESC_OUTPUT_TERM_LEN + TUD_VIDEO_DESC_STD_VS_LEN + \
                         (TUD_VIDEO_DESC_CS_VS_IN_LEN + 1) + CAMERA_FMT_LEN + TUD_VIDEO_DESC_STD_VS_LEN + 7)

#define CAMERA_DESCRIPTOR(_str, _ep, _w, _h, _fps, _epsize) \
    TUD_VIDEO_DESC_IAD(ITF_VC, 2, _str), \
    TUD_VIDEO_DESC_STD_VC(ITF_VC, 0, _str), \
    TUD_VIDEO_DESC_CS_VC(0x0150, TUD_VIDEO_DESC_CAMERA_TERM_LEN + TUD_VIDEO_DESC_OUTPUT_TERM_LEN, UVC_CLOCK, ITF_VS), \
    TUD_VIDEO_DESC_CAMERA_TERM(ENT_CAMERA, 0, 0, 0, 0, 0, 0), \
    TUD_VIDEO_DESC_OUTPUT_TERM(ENT_OUTPUT, VIDEO_TT_STREAMING, 0, ENT_CAMERA, 0), \
    TUD_VIDEO_DESC_STD_VS(ITF_VS, 0, 0, _str), \
    TUD_VIDEO_DESC_CS_VS_INPUT(1, CAMERA_FMT_LEN, _ep, 0, ENT_OUTPUT, 0, 0, 0, 0), \
    TUD_VIDEO_DESC_CS_VS_FMT_MJPEG(1, 1, 0, 1, 0, 0, 0, 0), \
    TUD_VIDEO_DESC_CS_VS_FRM_MJPEG_CONT(1, 0, _w, _h, _w * _h * 16, _w * _h * 16 * _fps, _w * _h * 2, \
        10000000 / _fps, 10000000 / _fps, 10000000 / _fps * _fps, 10000000 / _fps), \
    TUD_VIDEO_DESC_CS_VS_COLOR_MATCHING(VIDEO_COLOR_PRIMARIES_BT709, VIDEO_COLOR_XFER_CH_BT709, VIDEO_COLOR_COEF_SMPTE170M), \
    TUD_VIDEO_DESC_STD_VS(ITF_VS, 1, 1, _str), \
    TUD_VIDEO_DESC_EP_ISO(_ep, _epsize, 1)
