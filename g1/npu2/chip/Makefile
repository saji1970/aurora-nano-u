# Rev 1 with the NPU2 inside, in simulation. rev 1 is copied, never changed.
#   make test    the engine inside the chip on twelve photos, without an OS (about 40 minutes)
#   make linux   Linux with the driver, and Aurora OS
#   make boot    start Aurora OS and ask it about twelve photos (hours)
# PHOTOS is a folder of .jpg files with labels.json: {"name.jpg": 1 if a person is in it, else 0}
R      := ../build/chip/g1/rev1
B      := $(R)/build
PY     ?= python3
PHOTOS ?= ../build/photos
CROSS  := riscv64-unknown-elf-
SIM    ?= g1r1sim
.PHONY: tree sim files test linux boot
tree:
	./tree.sh
sim: tree
	$(MAKE) -C $(R) sim $(if $(findstring fast,$(SIM)),sim-fast)
files: tree
	$(PY) tools/make_net.py $(B) --photos $(PHOTOS) 12
test: sim files
	$(CROSS)gcc -march=rv64imafdc_zicsr_zifencei -mabi=lp64d -mcmodel=medany -O2 -Wall -ffreestanding -fno-builtin -nostdlib -Wl,--no-warn-rwx-segments \
	  -T $(R)/sw/baremetal/link.ld -o $(B)/npu2_test.elf $(R)/sw/baremetal/start.S $(R)/sw/baremetal/npu2_test.c -lgcc
	$(CROSS)objcopy -O binary $(B)/npu2_test.elf $(B)/npu2_test.bin
	cd $(B) && ./$(SIM) --strap 2 --no-usb --no-modem --load 0x80000000 npu2_test.bin --load 0x82000000 test.bin --max-cycles 200000000
linux: files
	$(R)/sw/linux/build.sh
# Linux is put into RAM directly, which saves the start from storage; the storage is there for /data
boot: sim files
	cd $(R) && scripts/mkstorage.sh build build/emmc.img
	cd $(B) && ./$(SIM) --strap 2 --load 0x80000000 linux/fw_jump.bin --load 0x80200000 linux/Image --load 0x87000000 linux/aurora-g1r1.dtb \
	  --emmc emmc.img --camera camera.bin --ppm npu2- --max-cycles 1000000000 --script "aurora> " $(CURDIR)/session.txt \
	  --send-after "aurora> " shell --send-after "# " npu2-check --send-after "# " exit --script "aurora> " $(CURDIR)/session2.txt | tee boot.log
	$(PY) tools/check_boot.py $(B)
