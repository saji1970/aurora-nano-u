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
TALK := main.c talk.c words.c apps.c voice.c speech.c lang.c hud.c modem.c npu.c net.c pins.c
HEADERS := aurora.h talk.h words.h apps.h voice.h speech.h lang.h
$(OUT)/aurora: $(TALK) camera.c image.c person.c $(HEADERS) ../netfile.h $(OUT)/font.h $(UAPI)/aurora_uapi.h
	$(CROSS)gcc $(CFLAGS) -D_GNU_SOURCE -fno-math-errno -o $@ $(TALK) camera.c image.c person.c -lm
# Aurora OS for this computer, to hold test conversations with: test/talk.py. Finds its files in the folder it runs in.
HOST := $(OUT)/host
talk-test: $(HOST)/aurora
	for t in test/*.talk; do python3 test/talk.py $(HOST)/aurora $$t || exit 1; done
$(HOST)/aurora: $(TALK) ../emulator/blocks.c $(HEADERS) $(OUT)/font.h
	@mkdir -p $(HOST)
	gcc -O1 -g -Wall -Wextra -fsanitize=address,undefined -fno-math-errno -D_GNU_SOURCE -DAURORA_EMULATOR -DAURORA_HOST -DDATA='"./data"' \
	  -DMODEM='"./modem"' -DLANG_NET='"./lang.net"' -DSPEECH_NET='"./speech.net"' -DSPEECH_LM='"./speech.lm"' -I$(UAPI) -I$(OUT) -o $@ $(TALK) ../emulator/blocks.c -lm
.PHONY: all talk-test
$(OUT)/npu2-check: npu2_check.c $(UAPI)/aurora_uapi.h
	@mkdir -p $(OUT)
	$(CROSS)gcc $(CFLAGS) -o $@ npu2_check.c
$(OUT)/scanner-check: scanner_check.c
	@mkdir -p $(OUT)
	$(CROSS)gcc $(CFLAGS) -o $@ scanner_check.c
