# Aurora G1 SoC, revision 1.
#   make sim       fetch CVA6 and build the Verilator model (build/g1r1sim)
#   make test      bare-metal test of every block on the simulated SoC
#   make sdboot    boot the same test from the simulated SD card
#   make linux     build OpenSBI, Linux and the Aurora OS user space
#   make boot      boot Aurora OS on the simulated SoC and run a scripted session
#   make fpga-size logic size on a Xilinx 7-series FPGA
CROSS   ?= riscv64-unknown-elf-
B       := build
CVA6    ?= $(B)/cva6
R0      := ../rtl
MARCH   := -march=rv64imafdc_zicsr_zifencei -mabi=lp64d -mcmodel=medany
THREADS ?= 1
# clang gives about twice the simulation speed of gcc on this model
HOSTCXX := $(shell command -v clang++ || echo g++)

RTL := $(addprefix rtl/,g1r1_cpu.sv g1r1_axi_bridge.sv g1r1_mem_arb.sv g1r1_plic.sv g1r1_display.sv \
         g1r1_camera.sv g1r1_spi.sv g1r1_bootrom.sv g1r1_uart16550.v aurora_g1r1_soc.sv) \
       $(addprefix $(R0)/,bus/g1_bus_decoder.v periph/g1_clint.v periph/g1_syscon.v \
         periph/g1_audio.v npu/g1_npu.v gpu/g1_gpu_slot.v) ../../rtl/an_mv_engine.v
SIM := sim/g1r1_mem_dpi.sv sim/g1r1_sim_top.sv

.PHONY: sim test sdboot linux boot fpga-size print-rtl clean
sim: $(B)/g1r1sim $(B)/bootrom.hex

$(B)/cva6.f: scripts/fetch_cva6.sh scripts/cva6_flist.py rtl/g1r1_cva6_config_pkg.sv
	@mkdir -p $(B)
	scripts/fetch_cva6.sh $(CVA6)
	python3 scripts/cva6_flist.py $(CVA6) rtl/g1r1_cva6_config_pkg.sv > $@

$(B)/g1r1sim: $(B)/cva6.f $(RTL) $(SIM) sim/g1r1_tb.cpp
	verilator --cc --exe --build -j 4 -O3 --threads $(THREADS) --x-assign fast --x-initial fast --noassert \
	  -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-BLKANDNBLK \
	  --top-module g1r1_sim_top --Mdir $(B)/obj -o ../g1r1sim -CFLAGS -march=native \
	  $(if $(findstring clang,$(HOSTCXX)),--compiler clang) -MAKEFLAGS "CXX=$(HOSTCXX) LINK=$(HOSTCXX) OPT_FAST=-O3 OPT_SLOW=-O1" \
	  $(CVA6)/verilator_config.vlt -f $(B)/cva6.f $(RTL) $(SIM) $(CURDIR)/sim/g1r1_tb.cpp > $(B)/verilator.log 2>&1 \
	  || { grep -E 'rror' $(B)/verilator.log | head -30; exit 1; }

$(B)/bootrom.hex: sw/bootrom/start.S sw/bootrom/bootrom.c sw/bootrom/bootrom.ld
	@mkdir -p $(B)
	$(CROSS)gcc $(MARCH) -Os -ffreestanding -fno-builtin -nostdlib -T sw/bootrom/bootrom.ld -o $(B)/bootrom.elf \
	  sw/bootrom/start.S sw/bootrom/bootrom.c
	$(CROSS)objcopy -O binary $(B)/bootrom.elf $(B)/bootrom.bin
	python3 ../scripts/bin2hex.py $(B)/bootrom.bin > $@

$(B)/tests.bin: sw/baremetal/start.S sw/baremetal/tests.c sw/baremetal/link.ld
	@mkdir -p $(B)
	$(CROSS)gcc $(MARCH) -O2 -ffreestanding -fno-builtin -nostdlib -T sw/baremetal/link.ld -o $(B)/tests.elf \
	  sw/baremetal/start.S sw/baremetal/tests.c -lgcc
	$(CROSS)objcopy -O binary $(B)/tests.elf $@

test: sim $(B)/tests.bin
	cd $(B) && ./g1r1sim --load 0x80000000 tests.bin --ppm test- --max-cycles 60000000

sdboot: sim $(B)/tests.bin
	python3 scripts/mkboot.py $(B)/sd-test.img 0x80000000:$(B)/tests.bin
	cd $(B) && ./g1r1sim --strap 1 --sd sd-test.img --max-cycles 120000000

linux:
	sw/linux/build.sh

# One line of sim/session.txt is typed at each prompt; screens are saved as build/screen<n>.ppm.
boot: sim
	scripts/mksd.sh $(B) $(B)/sd.img
	cd $(B) && ./g1r1sim --load 0x80000000 linux/fw_jump.bin --load 0x80200000 linux/Image \
	  --load 0x87000000 linux/aurora-g1r1.dtb --sd sd.img --ppm screen --max-cycles 1000000000 \
	  --script "aurora> " ../sim/session.txt

# needs Yosys with the slang front end, see syn/fpga.sh
fpga-size: $(B)/cva6.f $(B)/bootrom.hex
	syn/fpga.sh

clean:
	rm -rf $(B)

print-rtl:
	@echo $(RTL)
