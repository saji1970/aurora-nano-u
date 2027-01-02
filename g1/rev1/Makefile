# Aurora G1 SoC, revision 1.
#   make sim       fetch CVA6 and build the Verilator model (build/g1r1sim)
#   make test      bare-metal test of every block on the simulated SoC
#   make bootsrc   the same test, started by the boot ROM from built-in storage and from the SD card
#   make linux     build OpenSBI, Linux and the Aurora OS user space
#   make boot      power on, start Aurora OS from built-in storage, run a scripted session
#   make fpga-size logic size on a Xilinx 7-series FPGA
CROSS   ?= riscv64-unknown-elf-
B       := build
CVA6    ?= $(B)/cva6
USBDIR  ?= $(B)/usb_ohci
USBV    := $(USBDIR)/pythondata_misc_usb_ohci/verilog/UsbOhciWishbone_Dw32_Pc1_Pf48000000.v
R0      := ../rtl
MARCH   := -march=rv64imafdc_zicsr_zifencei -mabi=lp64d -mcmodel=medany
THREADS ?= 1
# clang gives about twice the simulation speed of gcc on this model
HOSTCXX := $(shell command -v clang++ || echo g++)

RTL := $(addprefix rtl/,g1r1_cpu.sv g1r1_axi_bridge.sv g1r1_mem_arb.sv g1r1_plic.sv g1r1_display.sv \
         g1r1_camera.sv g1r1_secure.sv g1r1_selftest.sv g1r1_spi.sv g1r1_gpio.sv g1r1_debug.sv g1r1_key.sv g1r1_bootrom.sv g1r1_uart16550.v g1r1_usb.sv g1r1_emmc.sv g1r1_hyperram.sv g1r1_panel.sv g1r1_ram.sv g1r1_image.sv g1r1_jpeg_huff.sv aurora_g1r1_soc.sv) \
       ../npu2/rtl/g1_npu2_sram.sv ../npu2/rtl/g1_npu2.sv \
       $(addprefix $(R0)/,bus/g1_bus_decoder.v periph/g1_clint.v periph/g1_syscon.v \
         periph/g1_audio.v npu/g1_npu.v gpu/g1_gpu_slot.v) ../../rtl/an_mv_engine.v $(USBV)
SIM := sim/g1r1_mem_dpi.sv sim/g1r1_sim_top.sv

.PHONY: sim boot-test unit-test panel-test npu2-test lang-test person-boot rgb-boot jtag-test chip-test image-test sim-fast test test-ihp test-7nm pins bootsrc linux emulator boot fpga-size print-rtl clean
sim: $(B)/g1r1sim $(B)/bootrom.hex
sim-fast: $(B)/g1r1sim-fast $(B)/bootrom.hex

$(B)/cva6.f: scripts/fetch_cva6.sh scripts/cva6_flist.py rtl/g1r1_cva6_config_pkg.sv
	@mkdir -p $(B)
	scripts/fetch_cva6.sh $(CVA6)
	python3 scripts/cva6_flist.py $(CVA6) rtl/g1r1_cva6_config_pkg.sv > $@

$(USBV): scripts/fetch_usb.sh
	scripts/fetch_usb.sh $(USBDIR)
	@touch $@

# g1r1sim has the two RAM chips of the glasses board at pin level; g1r1sim-fast
# has a fast stand-in for them, for work on software
$(B)/g1r1sim-fast: VARIANT := -GHYPERRAM=0 -CFLAGS -DFAST_RAM
$(B)/g1r1sim $(B)/g1r1sim-fast: $(B)/cva6.f $(RTL) $(SIM) sim/g1r1_tb.cpp sim/g1r1_usb_modem.h sim/g1r1_emmc.h sim/g1r1_hyperram.h sim/g1r1_panel.h sim/g1r1_jtag.h
	verilator --cc --exe --build -j 4 -O3 --threads $(THREADS) --x-assign fast --x-initial fast --noassert \
	  -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-BLKANDNBLK \
	  --top-module g1r1_sim_top --Mdir $@.obj -o ../$(@F) $(VARIANT) -CFLAGS -march=native \
	  -CFLAGS "$(shell pkg-config --cflags slirp)" -LDFLAGS "$(shell pkg-config --libs slirp)" \
	  $(if $(findstring clang,$(HOSTCXX)),--compiler clang) -MAKEFLAGS "CXX=$(HOSTCXX) LINK=$(HOSTCXX) OPT_FAST=-O3 OPT_SLOW=-O1" \
	  $(CVA6)/verilator_config.vlt -f $(B)/cva6.f $(RTL) $(SIM) $(CURDIR)/sim/g1r1_tb.cpp > $@.log 2>&1 \
	  || { grep -E 'rror' $@.log | head -30; exit 1; }

# The whole chip with its pads (stand-ins for IHP's), driven at its pins
$(B)/g1r1sim-chip: $(B)/cva6.f $(RTL) rtl/g1r1_chip.sv rtl/g1r1_reset.sv rtl/g1r1_uart_line.sv sim/g1r1_chip_top.sv sim/ihp130_pads.v sim/g1r1_tb.cpp $(wildcard sim/*.h)
	verilator --cc --exe --build -j 4 -O3 --x-assign fast --x-initial fast --noassert -DAURORA_SIM_PADS \
	  -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-BLKANDNBLK \
	  --top-module g1r1_sim_top --Mdir $@.obj -o ../$(@F) -CFLAGS -march=native \
	  -CFLAGS "$(shell pkg-config --cflags slirp)" -LDFLAGS "$(shell pkg-config --libs slirp)" \
	  $(if $(findstring clang,$(HOSTCXX)),--compiler clang) -MAKEFLAGS "CXX=$(HOSTCXX) LINK=$(HOSTCXX) OPT_FAST=-O3 OPT_SLOW=-O1" \
	  $(CVA6)/verilator_config.vlt -f $(B)/cva6.f $(RTL) rtl/g1r1_uart_line.sv rtl/g1r1_reset.sv rtl/g1r1_chip.sv sim/ihp130_pads.v sim/g1r1_chip_top.sv \
	  $(CURDIR)/sim/g1r1_tb.cpp > $@.log 2>&1 || { grep -E 'rror' $@.log | head -30; exit 1; }
# parts 1, 2 and 4 of the self test, and a power-on with RST_N high from the first moment
chip-test: $(B)/g1r1sim-chip $(B)/tests-1.sig $(B)/tests-2.sig $(B)/tests-4.sig $(B)/hello.sig
	cd $(B) && for p in 1 2 4; do ./g1r1sim-chip --strap 2 --load 0x80000000 tests-$$p.bin --load 0x87FFE000 tests-$$p.sig --emmc-blank 1024 --ppm chip-$$p- --max-cycles 60000000 > chip-$$p.log 2>&1 & done; \
	  ./g1r1sim-chip --no-reset --strap 2 --load 0x80000000 hello.bin --load 0x87FFE000 hello.sig --max-cycles 6000000 > chip-hello.log 2>&1 & wait; \
	  for p in 1 2 4; do echo "part $$p"; tail -n 14 chip-$$p.log | grep -E "RESULT|checks|broken|errors"; done; grep HELLO chip-hello.log && ! grep -L "RESULT: PASS" chip-1.log chip-2.log chip-4.log | grep .
	python3 tools/rgb_check.py $(B)/chip-2-rgb-last.ppm

# The chip as it goes into the 130 nm layout: IHP's own models of the SRAM blocks
IHP_PDK ?= $(SRC)/pdk/ihp
IHPMEM  := $(IHP_PDK)/ihp-sg13g2/libs.ref/sg13g2_sram/verilog
$(B)/layout/rtl.txt: $(B)/cva6.f $(B)/bootrom.hex $(RTL) layout/files.sh layout/rtl.py layout/ihp130_sram.sv
	layout/files.sh
$(B)/g1r1sim-ihp: $(B)/layout/rtl.txt $(SIM)
	verilator --cc --exe --build -j 4 -O3 --no-timing --x-assign fast --x-initial fast --noassert \
	  -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-BLKANDNBLK -Wno-MULTIDRIVEN \
	  --top-module g1r1_sim_top --Mdir $@.obj -o ../$(@F) -CFLAGS -march=native -DAURORA_IHP130_SRAM -DIHP_SRAM -DFUNCTIONAL \
	  -CFLAGS "$(shell pkg-config --cflags slirp)" -LDFLAGS "$(shell pkg-config --libs slirp)" \
	  $(if $(findstring clang,$(HOSTCXX)),--compiler clang) -MAKEFLAGS "CXX=$(HOSTCXX) LINK=$(HOSTCXX) OPT_FAST=-O3 OPT_SLOW=-O1" \
	  $(CVA6)/verilator_config.vlt -f $(B)/layout/cva6.f $(shell cat $(B)/layout/rtl.txt 2>/dev/null) \
	  $(wildcard $(IHPMEM)/RM_IHPSG13_*_bm_bist.v) $(IHPMEM)/RM_IHPSG13_1P_core_behavioral_bm_bist.v $(IHPMEM)/RM_IHPSG13_2P_core_behavioral_bm_bist_ideal.v \
	  $(SIM) $(CURDIR)/sim/g1r1_tb.cpp > $@.log 2>&1 || { grep -E 'rror' $@.log | head -30; exit 1; }
test-ihp: $(B)/g1r1sim-ihp $(B)/tests.sig
	cd $(B) && ./g1r1sim-ihp --strap 2 --load 0x80000000 tests.bin --load 0x87FFE000 tests.sig --emmc-blank 1024 --ppm test- --max-cycles 60000000

# The same with the stand-ins for the memory blocks of the 7 nm trial (layout7/)
$(B)/layout7/sram7.v: layout7/sram7.py
	python3 $< $(@D)
$(B)/layout7/cva6.f: $(B)/layout/rtl.txt
	@mkdir -p $(@D)
	sed 's|^.*/tc_sram_wrapper.sv|$(CURDIR)/layout7/tlb_sram.sv|' $(B)/layout/cva6.f > $@ && grep -q tlb_sram $@
$(B)/g1r1sim-7nm: $(B)/layout/rtl.txt $(B)/layout7/sram7.v $(B)/layout7/cva6.f layout7/tlb_sram.sv layout7/plic.sv $(SIM)
	verilator --cc --exe --build -j 4 -O3 --no-timing --x-assign fast --x-initial fast --noassert \
	  -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-BLKANDNBLK -Wno-MULTIDRIVEN \
	  --top-module g1r1_sim_top --Mdir $@.obj -o ../$(@F) -CFLAGS -march=native -DAURORA_IHP130_SRAM -DIHP_SRAM -DFUNCTIONAL \
	  -CFLAGS "$(shell pkg-config --cflags slirp)" -LDFLAGS "$(shell pkg-config --libs slirp)" \
	  $(if $(findstring clang,$(HOSTCXX)),--compiler clang) -MAKEFLAGS "CXX=$(HOSTCXX) LINK=$(HOSTCXX) OPT_FAST=-O3 OPT_SLOW=-O1" \
	  $(CVA6)/verilator_config.vlt -f $(B)/layout7/cva6.f $(patsubst rtl/g1r1_plic.sv,layout7/plic.sv,$(shell cat $(B)/layout/rtl.txt 2>/dev/null)) \
	  $(B)/layout7/sram7.v \
	  $(SIM) $(CURDIR)/sim/g1r1_tb.cpp > $@.log 2>&1 || { grep -E 'rror' $@.log | head -30; exit 1; }
test-7nm: $(B)/g1r1sim-7nm $(foreach p,1 2 4 8,$(B)/tests-$(p).bin $(B)/tests-$(p).sig)
	cd $(B) && for p in 1 2 4 8; do ./g1r1sim-7nm --strap 2 --load 0x80000000 tests-$$p.bin --load 0x87FFE000 tests-$$p.sig --emmc-blank 1024 --ppm test7-$$p- --max-cycles 60000000 > 7nm-$$p.log 2>&1 & done; wait; \
	  grep -H "FAIL\|RESULT\|^checks" 7nm-*.log; test "`cat 7nm-*.log | grep -c 'RESULT: PASS'`" = 4

# The key that signs the software. Without BOOT_KEY a trial key is made in build/
export BOOT_KEY ?= $(CURDIR)/$(B)/boot-key.pem
# DEBUG_OPEN=1 keeps the debug port open for good (trial chips)
DEBUG_OPEN ?= 0
$(B)/boot_key.hex: scripts/bootkey.py
	@mkdir -p $(B)
	python3 scripts/bootkey.py $(BOOT_KEY) $@ $(DEBUG_OPEN)
$(B)/bootrom.hex: sw/bootrom/start.S sw/bootrom/bootrom.c sw/bootrom/bootrom.ld sw/g1r1.h sw/emmc.h sw/panel.h $(B)/boot_key.hex
	$(CROSS)gcc $(MARCH) -Os -Wall -ffreestanding -fno-builtin -nostdlib -T sw/bootrom/bootrom.ld -o $(B)/bootrom.elf \
	  sw/bootrom/start.S sw/bootrom/bootrom.c
	$(CROSS)objcopy -O binary $(B)/bootrom.elf $(B)/bootrom.bin
	python3 ../scripts/bin2hex.py $(B)/bootrom.bin > $@
# the signed header of a program that the simulation puts at the start of RAM
$(B)/%.sig: $(B)/%.bin $(B)/bootrom.hex scripts/mkboot.py
	python3 scripts/mkboot.py --header $@ 0x80000000:$<

$(B)/tests.bin: sw/baremetal/start.S sw/baremetal/tests.c sw/baremetal/link.ld sw/g1r1.h sw/emmc.h sw/panel.h sw/jpeg.h
	@mkdir -p $(B)
	$(CROSS)gcc $(MARCH) -O2 -ffreestanding -fno-builtin -nostdlib -T sw/baremetal/link.ld -o $(B)/tests.elf \
	  sw/baremetal/start.S sw/baremetal/tests.c -lgcc
	$(CROSS)objcopy -O binary $(B)/tests.elf $@
# one of three parts of the tests: 1, 2 or 4
$(B)/tests-%.bin: $(B)/tests.bin
	$(CROSS)gcc $(MARCH) -O2 -DPARTS=$* -ffreestanding -fno-builtin -nostdlib -g -T sw/baremetal/link.ld -o $(B)/tests-$*.elf \
	  sw/baremetal/start.S sw/baremetal/tests.c -lgcc
	$(CROSS)objcopy -O binary $(B)/tests-$*.elf $@

# package and pin map: docs/pins.csv against the design
pins:
	python3 tools/pinmap.py --check

# image block alone, against Pillow
image-test: $(B)/image_tb
	python3 tools/image_test.py
$(B)/image_tb: rtl/g1r1_image.sv rtl/g1r1_ram.sv rtl/g1r1_jpeg_huff.sv sim/image_tb.cpp sw/jpeg.h
	verilator --cc --exe --build -j 4 -O3 --x-assign unique --x-initial unique -Wno-fatal -Wno-lint --top-module g1r1_image --Mdir $(B)/image_tb.obj \
	  -o ../image_tb rtl/g1r1_image.sv rtl/g1r1_ram.sv rtl/g1r1_jpeg_huff.sv $(CURDIR)/sim/image_tb.cpp > $(B)/image_tb.log 2>&1 || { grep -E 'rror' $(B)/image_tb.log | head -30; exit 1; }

test: sim $(B)/tests.sig
	cd $(B) && ./g1r1sim --strap 2 --load 0x80000000 tests.bin --load 0x87FFE000 tests.sig --emmc-blank 1024 --ppm test- --max-cycles 60000000
	python3 tools/rgb_check.py $(B)/test-rgb-last.ppm

# the debug port with OpenOCD and GDB (apt: openocd gdb-multiarch)
jtag-test: sim $(B)/tests-1.bin
	python3 tools/jtag_test.py

# power-on reset, SHA-256 and the memory self test alone
$(B)/unit_tb: rtl/g1r1_reset.sv rtl/g1r1_secure.sv rtl/g1r1_selftest.sv sim/unit_top.sv sim/unit_tb.cpp
	@mkdir -p $(B)
	verilator --cc --exe --build -j 4 -O3 --x-assign unique --x-initial unique -Wno-fatal -Wno-lint -Wno-MULTIDRIVEN --top-module unit_top --Mdir $(B)/unit_tb.obj \
	  -o ../unit_tb $(filter %.sv,$^) $(CURDIR)/sim/unit_tb.cpp > $(B)/unit_tb.log 2>&1 || { grep -E 'rror' $(B)/unit_tb.log | head -30; exit 1; }
unit-test: $(B)/unit_tb
	$(B)/unit_tb

# the display port alone, with random settings against a display that follows them
$(B)/panel_tb: rtl/g1r1_panel.sv sim/panel_tb.cpp
	@mkdir -p $(B)
	verilator --cc --exe --build -j 4 -O3 --x-assign unique --x-initial unique -Wno-fatal -Wno-lint --top-module g1r1_panel --Mdir $(B)/panel_tb.obj \
	  -o ../panel_tb rtl/g1r1_panel.sv $(CURDIR)/sim/panel_tb.cpp > $(B)/panel_tb.log 2>&1 || { grep -E 'rror' $(B)/panel_tb.log | head -30; exit 1; }
panel-test: $(B)/panel_tb
	$(B)/panel_tb

# the boot ROM: signed and forged software, delay settings of the RAM bus
$(B)/hello.bin: sw/baremetal/start.S sw/baremetal/hello.c sw/baremetal/link.ld sw/g1r1.h
	$(CROSS)gcc $(MARCH) -O2 -ffreestanding -fno-builtin -nostdlib -Wl,--no-warn-rwx-segments -T sw/baremetal/link.ld -o $(B)/hello.elf sw/baremetal/start.S sw/baremetal/hello.c
	$(CROSS)objcopy -O binary $(B)/hello.elf $@
boot-test: sim sim-fast $(B)/hello.bin
	python3 tools/boot_test.py

# built-in storage with a system on it; then blank, so that the SD card is tried
bootsrc: sim $(B)/tests.bin
	python3 scripts/mkboot.py $(B)/boot-test.img 0x80000000:$(B)/tests.bin --size 1M
	cd $(B) && ./g1r1sim --emmc boot-test.img --max-cycles 60000000
	cd $(B) && ./g1r1sim --emmc-blank 1024 --sd boot-test.img --max-cycles 120000000

# the network of the person detector (pip: tflite numpy pillow)
$(B)/person.net: tools/person_net.py ../npu2/tools/compile.py ../npu2/nets/person_320x240.tflite
	python3 tools/person_net.py $(B)

linux: $(B)/person.net
	sw/linux/build.sh
	cp $(B)/person.net $(B)/linux/person.net

# The NPU2 on photos, compared with TensorFlow Lite (pip: ai-edge-litert), without an OS.
# PHOTOS is a folder of .jpg files with labels.json: {"name.jpg": 1 if a person is in it, else 0}
PHOTOS ?= $(B)/photos
NPHOTO ?= 4
SIMBIN ?= $(B)/g1r1sim
npu2-test: $(SIMBIN) $(B)/bootrom.hex
	python3 tools/person_net.py $(B) --photos $(PHOTOS) $(NPHOTO)
	$(CROSS)gcc $(MARCH) -O2 -Wall -ffreestanding -fno-builtin -nostdlib -Wl,--no-warn-rwx-segments -T sw/baremetal/link.ld -o $(B)/npu2_test.elf \
	  sw/baremetal/start.S sw/baremetal/npu2_test.c -lgcc
	$(CROSS)objcopy -O binary $(B)/npu2_test.elf $(B)/npu2_test.bin
	$(MAKE) $(B)/npu2_test.sig
	cd $(B) && ./$(notdir $(SIMBIN)) --strap 2 --no-usb --no-modem --load 0x80000000 npu2_test.bin --load 0x87FFE000 npu2_test.sig --load 0x82000000 test.bin --max-cycles 200000000

# The language model of Aurora OS on the chip, without an OS: how long it takes. LANG=lang/lang.net
lang-test: $(SIMBIN) $(B)/bootrom.hex lang/lang.net
	riscv64-linux-gnu-gcc $(MARCH) -O2 -fno-math-errno -Wall -DLANG_NO_FILES -U_FORTIFY_SOURCE -static -no-pie -fno-pic -fno-stack-protector -Wl,--build-id=none -ffreestanding -fno-builtin -nostdlib -Wl,--no-warn-rwx-segments -T sw/baremetal/link.ld \
	  -o $(B)/lang_bench.elf sw/baremetal/start.S sw/baremetal/lang_bench.c sw/os/lang.c -lgcc
	$(CROSS)objcopy -O binary $(B)/lang_bench.elf $(B)/lang_bench.bin
	python3 -c 'import os, struct; open("$(B)/lang.size", "wb").write(struct.pack("<Q", os.path.getsize("lang/lang.net")))'
	$(MAKE) $(B)/lang_bench.sig
	cd $(B) && ./$(notdir $(SIMBIN)) --strap 2 --no-usb --no-modem --load 0x80000000 lang_bench.bin --load 0x87FFE000 lang_bench.sig \
	  --load 0x81FFF000 lang.size --load 0x82000000 ../lang/lang.net --max-cycles 200000000

# The same in Aurora OS: "is there a person in view?" for each photo, and the driver's own
# checks. Linux goes into RAM directly, the storage is there for /data
person-boot: $(SIMBIN) $(B)/bootrom.hex
	python3 tools/person_net.py $(B) --photos $(PHOTOS) $(NPHOTO)
	cmp -s $(B)/person.net $(B)/linux/person.net || $(MAKE) linux      # Linux carries the network
	scripts/mkstorage.sh $(B) $(B)/emmc-person.img
	for i in $$(seq $(NPHOTO)); do echo "is there a person in view?"; done > $(B)/person-session.txt
	printf '%s\n' status "power off" yes > $(B)/person-end.txt
	python3 scripts/mkboot.py --header $(B)/linux.sig 0x80000000:$(B)/linux/fw_jump.bin 0x80200000:$(B)/linux/Image 0x87000000:$(B)/linux/aurora-g1r1.dtb
	cd $(B) && ./$(notdir $(SIMBIN)) --strap 2 --load 0x87FFE000 linux.sig --load 0x80000000 linux/fw_jump.bin --load 0x80200000 linux/Image --load 0x87000000 linux/aurora-g1r1.dtb \
	  --emmc emmc-person.img --camera camera.bin --ppm person- --max-cycles 1000000000 --script "aurora> " person-session.txt \
	  --send-after "aurora> " shell --send-after "# " npu2-check --send-after "# " exit --script "aurora> " person-end.txt > person-boot.log
	python3 tools/check_person.py $(B) person-boot.log

# Aurora OS with a parallel display of 640 x 400 in place of the serial one, and the check of the
# scanner's port. SIMBIN=build/g1r1sim-fast is quicker
rgb-boot: $(SIMBIN) $(B)/bootrom.hex
	sed '/^\t\tdisplay@43000000/,/^\t\t}/s/"disabled"/"okay"/; /^\t\tpanel@43020000/a\\t\t\tstatus = "disabled";' sw/linux/aurora-g1r1.dts | dtc -q -I dts -O dtb -o $(B)/linux/rgb.dtb
	scripts/mkstorage.sh $(B) $(B)/emmc-rgb.img
	printf '%s\n' status > $(B)/rgb-session.txt; printf '%s\n' "power off" yes > $(B)/rgb-end.txt
	python3 scripts/mkboot.py --header $(B)/rgb.sig 0x80000000:$(B)/linux/fw_jump.bin 0x80200000:$(B)/linux/Image 0x87000000:$(B)/linux/rgb.dtb
	cd $(B) && ./$(notdir $(SIMBIN)) --strap 2 --load 0x87FFE000 rgb.sig --load 0x80000000 linux/fw_jump.bin --load 0x80200000 linux/Image --load 0x87000000 linux/rgb.dtb \
	  --emmc emmc-rgb.img --ppm rgb- --max-cycles 1000000000 --script "aurora> " rgb-session.txt \
	  --send-after "aurora> " shell --send-after "# " scanner-check --send-after "# " exit --script "aurora> " rgb-end.txt > rgb-boot.log
	grep "scanner picture: 0 of" $(B)/rgb-boot.log && grep "fb0: 640x400" $(B)/rgb-boot.log

# Power on with Aurora OS on the built-in storage; nothing is preloaded. One line
# of sim/session.txt is typed at each prompt; screens are saved as
# build/screen<n>.ppm (0 = start-up picture). A small command centre runs on this
# computer; the chip reaches it through its USB modem.
SESSION ?= ../sim/session.txt
boot: sim
	scripts/mkstorage.sh $(B) $(B)/emmc.img
	python3 tools/command_centre.py --dir $(B)/command-centre --say "Unit 2 is at the north gate." & c=$$!; \
	(cd $(B) && ./g1r1sim --emmc emmc.img --ppm screen --max-cycles 1000000000 \
	  --shot-after "Linux version" --script "aurora> " $(SESSION)); r=$$?; kill $$c; exit $$r

# Aurora OS for QEMU, in build/emulator/aurora-os
emulator:
	sw/emulator/build.sh

# needs Yosys with the slang front end, see syn/fpga.sh
fpga-size: $(B)/cva6.f $(B)/bootrom.hex
	syn/fpga.sh

clean:
	rm -rf $(B)

print-rtl:
	@echo $(RTL)
