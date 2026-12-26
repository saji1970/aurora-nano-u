# Aurora OS user space: /init and the aurora assistant, static RV64 binaries.
CROSS  ?= riscv64-linux-gnu-
OUT    ?= ../../build/linux/os
UAPI   ?= ../linux/drivers
CFLAGS := -O2 -Wall -Wextra -static -s -I$(UAPI) -I$(OUT)
all: $(OUT)/init $(OUT)/aurora
$(OUT)/font.h: mkfont.py
	@mkdir -p $(OUT)
	python3 mkfont.py > $@
$(OUT)/init: init.c
	@mkdir -p $(OUT)
	$(CROSS)gcc $(CFLAGS) -o $@ init.c
$(OUT)/aurora: main.c hud.c modem.c camera.c npu.c net.c image.c pins.c aurora.h $(OUT)/font.h $(UAPI)/aurora_uapi.h
	$(CROSS)gcc $(CFLAGS) -o $@ main.c hud.c modem.c camera.c npu.c net.c image.c pins.c
