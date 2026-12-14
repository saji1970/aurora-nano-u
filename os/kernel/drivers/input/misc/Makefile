# In the BSP kernel tree: add Kconfig.aurora to drivers/input/misc/Kconfig and enable
# CONFIG_INPUT_AURORA_TEMPLE_TOUCH. Out of tree:  make -C <kernel out dir> M=$PWD modules
ifneq ($(CONFIG_INPUT_AURORA_TEMPLE_TOUCH),)
obj-$(CONFIG_INPUT_AURORA_TEMPLE_TOUCH) += aurora_temple_touch_mod.o
else
obj-m += aurora_temple_touch_mod.o
endif
aurora_temple_touch_mod-y := aurora_temple_touch.o aurora_touch_gesture.o aurora_touch_pointer.o
