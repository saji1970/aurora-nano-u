# Board config: everything hardware-specific comes from the BSP's BoardConfig; Aurora adds sepolicy.
AURORA_BSP_BOARDCONFIG ?= device/qcom/kalama/BoardConfig.mk
-include $(AURORA_BSP_BOARDCONFIG)

BOARD_VENDOR_SEPOLICY_DIRS += device/aurora/glasses/sepolicy
SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += device/aurora/glasses/sepolicy/private

# Room for ~2.5 GB of models on /product.
BOARD_PRODUCTIMAGE_PARTITION_RESERVED_SIZE ?= 3221225472
