# Aurora glasses: AOSP product definitions.
PRODUCT_MAKEFILES := \
    $(LOCAL_DIR)/aurora_glasses.mk \
    $(LOCAL_DIR)/aurora_devkit.mk

COMMON_LUNCH_CHOICES := \
    aurora_glasses-trunk_staging-userdebug \
    aurora_devkit-trunk_staging-userdebug
