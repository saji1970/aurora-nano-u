# Aurora NPU2: make sim, make test
B := build
R1 := ../rev1
RTL := rtl/g1_npu2_sram.sv rtl/g1_npu2.sv $(R1)/rtl/g1r1_hyperram.sv sim/npu2_sim_top.sv
RQ ?= 2
PY ?= python3
.PHONY: sim test cpu-baseline clean
sim: $(B)/npu2sim-hyper $(B)/npu2sim
$(B)/npu2sim-hyper: H := 1
$(B)/npu2sim: H := 0
$(B)/npu2sim-hyper $(B)/npu2sim: $(RTL) sim/npu2_tb.cpp $(R1)/sim/g1r1_hyperram.h
	@mkdir -p $(B)
	verilator --cc --exe --build -j 2 -O3 --x-assign unique --x-initial unique --timing -Wno-fatal -Wno-lint --top-module npu2_sim_top \
	  -GHYPERRAM=$(H) -GRQ=$(RQ) --Mdir $@.obj -o ../$(@F) -CFLAGS "-O2 -DHYPER=$(H) -I$(CURDIR)/$(R1)/sim" $(RTL) $(CURDIR)/sim/npu2_tb.cpp > $@.log 2>&1 \
	  || { grep -E 'rror' $@.log | head -30; exit 1; }
# a real network against TensorFlow Lite: needs pip install ai-edge-litert tflite numpy pillow
test: sim
	$(PY) tools/check.py
clean:
	rm -rf $(B)
# the synthesized netlist (syn/synth_ihp.sh) instead of the source, with signal activity for syn/power.tcl
$(B)/npu2sim-gates: $(B)/syn/npu2.v sim/npu2_tb.cpp sim/npu2_sim_top.sv sim/ihp_sram_model.v
	python3 ../../scripts/lib2models.py $(IHP_PDK)/ihp-sg13g2/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell_typ_1p20V_25C.lib $< $(B)/cells.v
	verilator --cc --exe --build -j 2 -O3 --output-split 20000 --trace --trace-underscore --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint --top-module npu2_sim_top -DGATES -GHYPERRAM=0 \
	  --Mdir $@.obj -o ../$(@F) -CFLAGS "-O0 -DHYPER=0 -I$(CURDIR)/$(R1)/sim" $(B)/cells.v $< sim/ihp_sram_model.v $(R1)/rtl/g1r1_hyperram.sv sim/npu2_sim_top.sv $(CURDIR)/sim/npu2_tb.cpp > $@.log 2>&1 \
	  || { grep -E 'rror' $@.log | head; exit 1; }
# the same network on the CVA6 core of rev 1 (needs `make sim` there; about half an hour)
cpu-baseline:
	@mkdir -p $(B)
	$(PY) tools/cpu_baseline.py $(B)/net.h
	riscv64-unknown-elf-gcc -march=rv64imafdc_zicsr_zifencei -mabi=lp64d -mcmodel=medany -O3 -ffreestanding -fno-builtin -nostdlib -I$(B) \
	  -T $(R1)/sw/baremetal/link.ld -o $(B)/cpu.elf $(R1)/sw/baremetal/start.S sw/cpu_baseline.c -lgcc
	riscv64-unknown-elf-objcopy -O binary $(B)/cpu.elf $(B)/cpu.bin
	cd $(R1)/build && ./g1r1sim --strap 2 --no-usb --no-modem --load 0x80000000 $(CURDIR)/$(B)/cpu.bin --max-cycles 400000000
