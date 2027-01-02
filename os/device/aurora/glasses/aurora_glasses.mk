# Aurora glasses (EVT main board, QCM8550). Same OS as the dev kit plus the glasses' own
# hardware: two microLED/waveguide displays, the temple touchpad, arm thermistors, privacy LED.
AURORA_BSP_PRODUCT_MK ?= device/qcom/kalama/kalama.mk
$(call inherit-product-if-exists, $(AURORA_BSP_PRODUCT_MK))

$(call inherit-product, device/aurora/glasses/device.mk)

# The QCM8550's modem: Android's phone services, for calls and texts through the glasses' own SIM.
# The radio HAL and VoLTE (IMS) come with the modem's BSP; most networks need VoLTE for any voice call.
# The dev kit's QCS8550 has no modem, so this is not in device.mk.
$(call inherit-product, $(SRC_TARGET_DIR)/product/telephony.mk)
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.telephony.gsm.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.telephony.gsm.xml \
    frameworks/native/data/etc/android.hardware.telephony.ims.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.telephony.ims.xml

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
