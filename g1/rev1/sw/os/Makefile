# Aurora OS user space: /init and the aurora assistant, static RV64 binaries.
CROSS  ?= riscv64-linux-gnu-
OUT    ?= ../../build/linux/os
UAPI   ?= ../linux/drivers
CFLAGS := -O2 -Wall -Wextra -static -s -I$(UAPI) -I$(OUT)
all: $(OUT)/init $(OUT)/aurora $(OUT)/npu2-check $(OUT)/scanner-check
$(OUT)/font.h: mkfont.py
	@mkdir -p $(OUT)
	python3 mkfont.py > $@
$(OUT)/init: init.c
	@mkdir -p $(OUT)
	$(CROSS)gcc $(CFLAGS) -o $@ init.c
$(OUT)/aurora: main.c lang.c hud.c modem.c camera.c npu.c net.c image.c pins.c person.c aurora.h lang.h ../netfile.h $(OUT)/font.h $(UAPI)/aurora_uapi.h
	$(CROSS)gcc $(CFLAGS) -fno-math-errno -o $@ main.c lang.c hud.c modem.c camera.c npu.c net.c image.c pins.c person.c
$(OUT)/npu2-check: npu2_check.c $(UAPI)/aurora_uapi.h
	@mkdir -p $(OUT)
	$(CROSS)gcc $(CFLAGS) -o $@ npu2_check.c
$(OUT)/scanner-check: scanner_check.c
	@mkdir -p $(OUT)
	$(CROSS)gcc $(CFLAGS) -o $@ scanner_check.c
