# The eye of the next chip: make sim; make test PHOTOS=dir; make prove. Needs verilator; pip: ai-edge-litert tflite numpy pillow yowasp-yosys z3-solver
B := build
RTL := ../../npu2/rtl/g1_npu2_sram.sv ../../npu2/rtl/g1_npu2.sv rtl/g1n_sha256.sv rtl/g1n_gate.sv rtl/g1n_eye.sv
PY ?= python3
.PHONY: sim test prove clean
sim: $(B)/eyesim
$(B)/eyesim: $(RTL) sim/eye_tb.cpp
	@mkdir -p $(B)
	verilator --cc --exe --build -j 4 -O3 --x-assign unique --x-initial unique --public-flat-rw -Wno-fatal -Wno-lint --top-module g1n_eye \
	  --Mdir $@.obj -o ../$(@F) -CFLAGS "-O2" $(RTL) $(CURDIR)/sim/eye_tb.cpp > $@.log 2>&1 || { grep -A3 rror $@.log | head -40; exit 1; }
test: sim
	$(PY) tools/check.py --photos $(PHOTOS)
	$(PY) tools/check.py --photos $(PHOTOS) --n 2 --skip 3 --every 3 --after 2 --blank 1500000 --stall 5
	$(PY) tools/check.py --photos $(PHOTOS) --n 1 --cpp 24 --blank 100000 --late
	$(PY) tools/check.py --photos $(PHOTOS) --n 1 --skip 4 --blank 100000 --late --uncovered software
	$(PY) tools/check.py --photos $(PHOTOS) --n 1 --skip 4 --blank 100000 --late --uncovered wearer
prove:
	$(PY) formal/prove.py
clean:
	rm -rf $(B)
