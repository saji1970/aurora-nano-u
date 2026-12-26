idf_component_register(
    SRCS main.c board.c usb.c touchpad.c buttons.c camera.c imu.c lidar.c projector.c nano.c
    INCLUDE_DIRS .
    PRIV_REQUIRES esp_driver_i2c esp_driver_spi esp_driver_gpio esp_driver_ledc esp_driver_touch_sens
                  esp_lcd esp_timer nvs_flash usb vl53l5cx)

# TinyUSB is built with this project's own list of USB classes.
idf_component_get_property(tusb_lib espressif__tinyusb COMPONENT_LIB)
target_include_directories(${tusb_lib} PUBLIC "${COMPONENT_DIR}/tusb")
