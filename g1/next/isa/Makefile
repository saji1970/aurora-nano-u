# The glasses instructions, see README.md.   make unit: the arithmetic alone, 2 minutes at most
#   make chip   rev 1's simulator with the instructions (first `make sim` in ../../rev1)
#   make data run-pic run-lm   the jobs on it, about 15 and 60 minutes
B := build
unit: $(B)/ops_tb
	$(B)/ops_tb
$(B)/ops_tb: rtl/g1x_ops.sv sim/ops_tb.cpp sw/glasses.h
	@mkdir -p $(B)
	verilator --cc --exe --build -O3 --Mdir $(B)/ops.obj -Wno-fatal -Wno-lint --top-module g1x_ops -o ../ops_tb rtl/g1x_ops.sv $(CURDIR)/sim/ops_tb.cpp > $(B)/ops.log 2>&1 || { cat $(B)/ops.log; exit 1; }
chip:
	tools/build_chip.sh $(B)
data:
	@mkdir -p $(B)
	python3 tools/mkdata.py $(B)/data.bin
	python3 tools/lang8.py ../../rev1/lang/lang.net ../../rev1/sw/os/lang.c $(B)
	python3 -c "import os, struct; open('$(B)/net.len', 'wb').write(struct.pack('<2I', os.path.getsize('../../rev1/lang/lang.net'), os.path.getsize('$(B)/lang8.net')))"
run-pic: data
	sw/build.sh r1 1 pic -DZKN && tools/run_r1.sh $(B)/isasim pic
run-lm: data
	sw/build.sh r1 2 lm && tools/run_r1.sh $(B)/isasim lm
run-npu2: data
	SRC=sw/npu2_lang.c sw/build.sh r1 0 npu && tools/run_r1.sh $(B)/isasim npu
quality: data				# CLINC=data_full.json from clinc/oos-eval
	for v in 1 2; do cc -O2 -I../../rev1/sw/os -Isw -DLINEAR8=$$v -DLANG_NET='"build/lang8.net"' ../../rev1/lang/check.c $(B)/lang8.c -o $(B)/c$$v -lm || exit 1; done
	cc -O2 -I../../rev1/sw/os -DLANG_NET='"../../rev1/lang/lang.net"' ../../rev1/lang/check.c ../../rev1/sw/os/lang.c -o $(B)/c0 -lm
	python3 tools/quality.py $(CLINC)
area:
	tools/area.sh $(LIB_TYP) $(LIB_SLOW)
.PHONY: unit chip data run-pic run-lm run-npu2 quality area
