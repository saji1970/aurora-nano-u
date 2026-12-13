# Aurora OS on a QCS8550 development kit (Thundercomm C8550 / Lantronix Open-Q 8550 class).
# This is the first target: no glasses hardware and no direct Qualcomm agreement needed.
# The kit maker's Android BSP (Qualcomm "LA" release for kalama = SM8550/QCS8550) supplies the
# kernel, device tree and the closed vendor blobs (GPU, camera ISP, Hexagon, audio DSP, Wi-Fi).
#
# Put the kit's BSP tree in device/qcom/kalama (or wherever its vendor makefile lives) and point
# AURORA_BSP_PRODUCT_MK at it if the path differs.
AURORA_BSP_PRODUCT_MK ?= device/qcom/kalama/kalama.mk
$(call inherit-product-if-exists, $(AURORA_BSP_PRODUCT_MK))

$(call inherit-product, device/aurora/glasses/device.mk)

PRODUCT_NAME := aurora_devkit
PRODUCT_DEVICE := kalama
PRODUCT_BRAND := Aurora
PRODUCT_MODEL := Aurora OS dev kit
PRODUCT_MANUFACTURER := Aurora

# The dev kit drives an HDMI/DSI monitor instead of the lenses: emulate the lens display size.
PRODUCT_PRODUCT_PROPERTIES += ro.aurora.display.emulate_lens=1
