# Aurora glasses (EVT main board, QCM8550). Same OS as the dev kit plus the glasses' own
# hardware: two microLED/waveguide displays, the temple touchpad, arm thermistors, privacy LED.
AURORA_BSP_PRODUCT_MK ?= device/qcom/kalama/kalama.mk
$(call inherit-product-if-exists, $(AURORA_BSP_PRODUCT_MK))

$(call inherit-product, device/aurora/glasses/device.mk)

PRODUCT_NAME := aurora_glasses
PRODUCT_DEVICE := aurora
PRODUCT_BRAND := Aurora
PRODUCT_MODEL := Aurora Glasses
PRODUCT_MANUFACTURER := Aurora

# Lens display: 640 x 480 per eye, same 2D image to both (see docs/aurora-os-architecture.md).
PRODUCT_PRODUCT_PROPERTIES += \
    ro.sf.lcd_density=160 \
    ro.surface_flinger.primary_display_orientation=ORIENTATION_0 \
    persist.aurora.display.mirror_to_second_dsi=1

# Temple touchpad input config and key map.
PRODUCT_COPY_FILES += \
    device/aurora/glasses/keylayout/aurora-temple-touch.kl:$(TARGET_COPY_OUT_VENDOR)/usr/keylayout/aurora-temple-touch.kl \
    device/aurora/glasses/keylayout/aurora-temple-touch.idc:$(TARGET_COPY_OUT_VENDOR)/usr/idc/aurora-temple-touch.idc
