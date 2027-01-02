# Trial layout of the core of the Aurora G1 rev 1 chip (everything inside the pad ring) in ASAP7, a
# made-up 7 nm process for research and teaching. Run with layout7/run.sh, which sets REV1.
export PLATFORM         = asap7
export DESIGN_NAME      = aurora_g1r1_soc
export DESIGN_NICKNAME  = g1r1_7nm

RAMS = $(basename $(notdir $(wildcard $(REV1)/build/layout7/aurora7_*.lef)))
export SYNTH_HDL_FRONTEND = slang
export VERILOG_FILES    = $(REV1)/layout7/cells7.v $(REV1)/build/layout7/sram7.v $(addprefix $(REV1)/,$(patsubst rtl/g1r1_plic.sv,layout7/plic.sv,$(shell cat $(REV1)/build/layout/rtl.txt)))
export SYNTH_SLANG_ARGS = -f $(REV1)/build/layout7/cva6.f -D AURORA_IHP130 -D AURORA_IHP130_SRAM -D IHP_SRAM --allow-use-before-declare --ignore-initial
export VERILOG_TOP_PARAMS = BOOTROM_FILE {"$(REV1)/build/bootrom.hex"}
export SDC_FILE         = $(REV1)/layout7/constraint.sdc

# Built for the slow chip (0.63 V, 100 C), as in 130 nm; hold times also in the fast one (0.77 V)
export CORNER           = WC
export CORNERS          = slow fast
export SLOW_LIB_FILES   = $(WC_NLDM_LIB_FILES) $(foreach m,$(RAMS),$(REV1)/build/layout7/$(m)_slow.lib)
export FAST_LIB_FILES   = $(BC_NLDM_LIB_FILES) $(foreach m,$(RAMS),$(REV1)/build/layout7/$(m)_fast.lib)
export ADDITIONAL_LIBS  = $(foreach m,$(RAMS),$(REV1)/build/layout7/$(m)_slow.lib)
export ADDITIONAL_LEFS  = $(foreach m,$(RAMS),$(REV1)/build/layout7/$(m).lef)
# The memories have no drawing inside
export GDS_ALLOW_EMPTY  = aurora7_.*

# As in 130 nm: our blocks stay apart, clocks switched off for groups of 8 or more
export SYNTH_HIERARCHICAL = 1
export SYNTH_MEMORY_MAX_BITS = 70000
export INFER_CLKGATES   = 1
export INFER_CLKGATES_MIN_NET_SIZE = 8
export POS_CLKGATE_AND_PORTS = ICGx1_ASAP7_75t_R ENA:CLK:GCLK -tie_lo SE

export CORE_UTILIZATION = 55
export CORE_ASPECT_RATIO = 1
export CORE_MARGIN      = 2
export PLACE_DENSITY    = 0.60
export MACRO_PLACE_HALO = 3 3
export SKIP_FLOORPLAN_REPAIR_TIMING = 1
export POST_FLOORPLAN_TCL = $(REV1)/layout7/delays.tcl
export PRE_CTS_TCL = $(REV1)/layout7/clock_ends.tcl
export TNS_END_PERCENT  = 0
export LEC_CHECK        = 0
export SKIP_REPORT_METRICS = 1
