# The small eye chip: make sim; make test PHOTOS=dir; make prove; make area. Needs verilator; pip: see ../eye/Makefile
B := build
EYE := ../eye/rtl
RTL := ../../npu2/rtl/g1_npu2_sram.sv ../../npu2/rtl/g1_npu2.sv $(EYE)/g1n_sha256.sv $(EYE)/g1n_gate.sv $(EYE)/g1n_eye.sv $(wildcard rtl/*.sv) sim/g1e_fuses.sv
PY ?= python3
.PHONY: sim test prove area clean
sim: $(B)/chipsim
# short reset and lamp times, otherwise every test waits for them
$(B)/chipsim: $(RTL) sim/chip_tb.cpp
	@mkdir -p $(B)
	verilator --cc --exe --build -j 4 -O3 --x-assign unique --x-initial unique -Wno-fatal -Wno-lint --top-module g1e_chip -GRST=10 -GHOLD=18 -GSETTLE=10 \
	  --Mdir $@.obj -o ../$(@F) -CFLAGS "-O2" $(RTL) $(CURDIR)/sim/chip_tb.cpp > $@.log 2>&1 || { grep -A3 rror $@.log | head -40; exit 1; }
test: sim
	$(PY) tools/check.py --photos $(PHOTOS)
prove:
	$(PY) formal/prove.py
area:
	sh syn/area.sh
clean:
	rm -rf $(B)
