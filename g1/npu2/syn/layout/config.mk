# Trial layout of the NPU2 as a block (no pads) with OpenROAD-flow-scripts, IHP
# SG13G2. Run by syn/layout.sh after syn/synth_ihp.sh.
export DESIGN_NAME     = g1_npu2
export DESIGN_NICKNAME = g1_npu2
export PLATFORM        = ihp-sg13g2
D := $(NPU2)/syn/layout
S := $(IHP_PDK)/ihp-sg13g2/libs.ref/sg13g2_sram
M := RM_IHPSG13_1P_2048x64_c2_bm_bist RM_IHPSG13_1P_64x64_c2_bm_bist
export SYNTH_NETLIST_FILES = $(NPU2)/build/syn/npu2.v
export VERILOG_FILES       = $(NPU2)/build/syn/npu2.v
export SDC_FILE            = $(D)/constraint.sdc
export ADDITIONAL_LEFS     = $(foreach m,$(M),$(S)/lef/$(m).lef)
export ADDITIONAL_SLOW_LIBS = $(foreach m,$(M),$(S)/lib/$(m)_slow_1p08V_125C.lib)
export ADDITIONAL_TYP_LIBS  = $(foreach m,$(M),$(S)/lib/$(m)_typ_1p20V_25C.lib)
export ADDITIONAL_FAST_LIBS = $(foreach m,$(M),$(S)/lib/$(m)_fast_1p32V_m55C.lib)
export ADDITIONAL_GDS      = $(foreach m,$(M),$(S)/gds/$(m).gds)
export CORNERS             = slow typ fast
export DIE_AREA            = 0 0 2450 2450
export CORE_AREA           = 20 20 2430 2430
export PLACE_DENSITY       = 0.50
export MACRO_PLACE_HALO    = 40 40
export PDN_TCL             = $(D)/pdn.tcl
export GLOBAL_CONNECT_TCL  = $(D)/global_connect.tcl
export TNS_END_PERCENT     = 20
export SKIP_CTS_REPAIR_TIMING = 0
