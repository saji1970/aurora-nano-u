# Aurora G1 SoC, revision 0: build the simulator, the boot ROM and the tests.
#
#   make sim        build the Verilator model (build/g1sim)
#   make test       bare-metal self test on the simulated SoC
#   make linux      build Linux 6.8 (no-MMU, RV32) + the G1 user space from source
#   make boot       boot that Linux on the simulated SoC and run the NPU demo
#   make lint       Verilator lint of the SoC RTL

CROSS    ?= riscv64-unknown-elf-
CC        = $(CROSS)gcc
OBJCOPY   = $(CROSS)objcopy
ARCH      = -march=rv32ima_zicsr_zifencei -mabi=ilp32
B         = build

RTL = rtl/core/g1_rv32ima_core.v rtl/bus/g1_bus_decoder.v rtl/periph/g1_bootrom.v \
      rtl/periph/g1_clint.v rtl/periph/g1_uart16550.v rtl/periph/g1_syscon.v \
      rtl/periph/g1_plic.v rtl/periph/g1_audio.v \
      rtl/npu/g1_npu.v ../rtl/an_mv_engine.v rtl/gpu/g1_gpu_slot.v rtl/mem/g1_sram.v \
      rtl/mem/g1_dram_dpi.v rtl/aurora_g1_soc.v sim/g1_sim_top.v

.PHONY: sim test lint linux boot clean fpga-files synth
sim: $(B)/g1sim $(B)/bootrom.hex

$(B)/g1sim: $(RTL) sim/g1_tb.cpp
	@mkdir -p $(B)
	verilator --cc --exe --build -j 4 -O3 --x-assign fast --x-initial fast --noassert \
	  -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL \
	  --top-module g1_sim_top --Mdir $(B)/obj -o ../g1sim \
	  -CFLAGS "-O2" $(RTL) $(CURDIR)/sim/g1_tb.cpp

$(B)/bootrom.hex: sw/bootrom/bootrom.S
	@mkdir -p $(B)
	$(CC) $(ARCH) -nostdlib -Ttext=0x1000 -o $(B)/bootrom.elf $<
	$(OBJCOPY) -O binary $(B)/bootrom.elf $(B)/bootrom.bin
	python3 scripts/bin2hex.py $(B)/bootrom.bin > $@

$(B)/tests.bin: sw/baremetal/crt0.S sw/baremetal/tests.c sw/baremetal/g1.h sw/baremetal/link.ld
	@mkdir -p $(B)
	$(CC) $(ARCH) -O2 -ffreestanding -nostdlib -fno-builtin -T sw/baremetal/link.ld \
	  -o $(B)/tests.elf sw/baremetal/crt0.S sw/baremetal/tests.c
	$(OBJCOPY) -O binary $(B)/tests.elf $@

test: sim $(B)/tests.bin
	cd $(B) && ./g1sim --load 0x80000000 tests.bin --max-cycles 20000000

lint:
	verilator --lint-only -Wall -Wno-fatal -Wno-BLKSEQ --top-module aurora_g1_soc \
	  $(filter-out sim/g1_sim_top.v rtl/mem/g1_dram_dpi.v,$(RTL))

linux:
	./sw/linux/build.sh

boot: sim
	cd $(B) && ./g1sim --load 0x80000000 linux/Image --load 0x83F00000 linux/aurora-g1.dtb --max-cycles 1000000000 \
	  --send-after "g1> " "npu" --send-after "g1> " "mic" \
	  --send-after "g1> " "irqs" --send-after "g1> " "info" --send-after "g1> " "poweroff"

clean:
	rm -rf $(B)

# FPGA: firmware image for the block-RAM build, and a Yosys 7-series mapping check
fpga-files: $(B)/bootrom.hex $(B)/tests.bin
	python3 scripts/bin2hex.py $(B)/tests.bin > $(B)/tests.hex

synth: fpga-files
	cd $(B) && yosys -q -l yosys.log ../fpga/synth_yosys.ys && cat yosys_xc7_stat.txt | tail -40
