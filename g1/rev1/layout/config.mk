# Trial layout of the Aurora G1 rev 1 core area in IHP SG13G2 (130 nm), OpenROAD flow scripts.
# No pads yet: the ports are plain pins at the edge. Run with layout/run.sh.
export REV1             = /home/user/aurora-nano-u/g1/rev1
export PLATFORM         = ihp-sg13g2
export DESIGN_NAME      = aurora_g1r1_soc
export DESIGN_NICKNAME  = g1r1

# The two-port SRAM blocks are not in the flow's own copy of the PDK
IHP_PDK ?= /work/pdk/ihp
SRAMDIR = $(IHP_PDK)/ihp-sg13g2/libs.ref/sg13g2_sram
SRAMS = RM_IHPSG13_1P_512x64_c2_bm_bist RM_IHPSG13_1P_256x48_c2_bm_bist \
        RM_IHPSG13_1P_2048x64_c2_bm_bist RM_IHPSG13_1P_64x64_c2_bm_bist RM_IHPSG13_1P_256x64_c2_bm_bist \
        $(foreach s,512x32 512x8 256x8 256x16,RM_IHPSG13_2P_$(s)_c2_bm_bist)

export SYNTH_HDL_FRONTEND = slang
export VERILOG_FILES    = $(addprefix $(REV1)/,layout/ihp130_cells.v $(shell cat $(REV1)/build/layout/rtl.txt))
export SYNTH_SLANG_ARGS = -f $(REV1)/build/layout/cva6.f -D AURORA_IHP130 -D AURORA_IHP130_SRAM -D IHP_SRAM --allow-use-before-declare --ignore-initial
export VERILOG_TOP_PARAMS = BOOTROM_FILE {"$(REV1)/build/bootrom.hex"}
export SDC_FILE         = $(REV1)/layout/constraint.sdc

# and our own cell for a bit of the key, made by layout/keybit.py
KEYBIT = $(REV1)/build/layout/aurora_keybit
export ADDITIONAL_LEFS  = $(foreach m,$(SRAMS),$(SRAMDIR)/lef/$(m).lef) $(KEYBIT).lef
export ADDITIONAL_GDS   = $(foreach m,$(SRAMS),$(SRAMDIR)/gds/$(m).gds) $(KEYBIT).gds
export ADDITIONAL_LIBS  = $(foreach m,$(SRAMS),$(SRAMDIR)/lib/$(m)_typ_1p20V_25C.lib) $(KEYBIT)_typ_1p20V_25C.lib

export SYNTH_HIERARCHICAL = 1
export SYNTH_MEMORY_MAX_BITS = 70000

export CORE_UTILIZATION = 49
# 0.66 left a third of the area over 80 % full, and the detailed router stuck at 320,000 violations
export PLACE_DENSITY    = 0.54
export MACRO_PLACE_HALO = 10 10
export MACRO_PLACEMENT_TCL = $(REV1)/layout/macros.tcl
export PDN_TCL          = $(REV1)/layout/pdn.tcl
export GLOBAL_CONNECT_TCL = $(REV1)/layout/global_connect.tcl
export GND_NETS_VOLTAGES = VSS 0
# Before placement there are no real wire lengths; timing repair starts after it
export SKIP_FLOORPLAN_REPAIR_TIMING = 1
# Most flip-flops have no reset and tie that pin high: share the tie cells through
# buffers instead of one tie cell for each of the 57,000
export SKIP_REPAIR_TIE_FANOUT = 1
export TNS_END_PERCENT  = 0
# Aim at 50 MHz in the slow corner (1.08 V, 125 C), check hold times in the fast one
export CORNERS          = slow fast
export ADDITIONAL_SLOW_LIBS = $(foreach m,$(SRAMS),$(SRAMDIR)/lib/$(m)_slow_1p08V_125C.lib) $(KEYBIT)_slow_1p08V_125C.lib
export ADDITIONAL_FAST_LIBS = $(foreach m,$(SRAMS),$(SRAMDIR)/lib/$(m)_fast_1p32V_m55C.lib) $(KEYBIT)_fast_1p32V_m40C.lib
# The flow's own equivalence check does not know the SRAM blocks. layout/same.py
# compares the netlists instead (see docs/layout.md)
export LEC_CHECK        = 0
# The flow's statistics after each step take longer than the step; layout/timing.tcl measures
export SKIP_REPORT_METRICS = 1
# Switch the clock off for every group of 8 or more flip-flops that keeps its value
export INFER_CLKGATES   = 1
export INFER_CLKGATES_MIN_NET_SIZE = 8
export POS_CLKGATE_AND_PORTS = sg13g2_lgcp_1 GATE:CLK:GCLK
# The strips along the memory blocks are full: a cell pushed out of one by the clock cells has to go further
export DETAIL_PLACEMENT_ARGS = -max_displacement {4000 400}
