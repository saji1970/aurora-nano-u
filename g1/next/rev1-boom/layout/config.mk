# Trial layout of one medium BOOM core with its first caches in IHP SG13G2, with the settings of
# g1/rev1/layout/config.mk, so that the two can be compared. Run with run.sh.
export PLATFORM         = ihp-sg13g2
export DESIGN_NAME      = BoomTile
export DESIGN_NICKNAME  = boomtile
IHP_PDK ?= /work/pdk/ihp
SRAMDIR = $(IHP_PDK)/ihp-sg13g2/libs.ref/sg13g2_sram
SRAMS = RM_IHPSG13_1P_64x64_c2_bm_bist RM_IHPSG13_1P_512x64_c2_bm_bist RM_IHPSG13_1P_512x32_c2_bm_bist RM_IHPSG13_1P_512x16_c2_bm_bist \
        RM_IHPSG13_2P_64x32_c2 \
        $(foreach s,512x32 1024x16 256x32 256x16 256x8 64x22,RM_IHPSG13_2P_$(s)_c2_bm_bist)

export SYNTH_HDL_FRONTEND = slang
export VERILOG_FILES    = $(shell cat $(OUT)/rtl.txt)
export SYNTH_SLANG_ARGS = --allow-use-before-declare --ignore-initial
export SDC_FILE         = $(HERE)/tile.sdc
export ADDITIONAL_LEFS  = $(foreach m,$(SRAMS),$(SRAMDIR)/lef/$(m).lef)
export ADDITIONAL_GDS   = $(foreach m,$(SRAMS),$(SRAMDIR)/gds/$(m).gds)
export ADDITIONAL_LIBS  = $(foreach m,$(SRAMS),$(SRAMDIR)/lib/$(m)_typ_1p20V_25C.lib)
export ADDITIONAL_SLOW_LIBS = $(foreach m,$(SRAMS),$(SRAMDIR)/lib/$(m)_slow_1p08V_125C.lib)
export ADDITIONAL_FAST_LIBS = $(foreach m,$(SRAMS),$(SRAMDIR)/lib/$(m)_fast_1p32V_m55C.lib)
export CORNERS          = slow fast

export SYNTH_HIERARCHICAL = 1
export SYNTH_MEMORY_MAX_BITS = 70000
export CORE_UTILIZATION = 55
export PLACE_DENSITY    = 0.65
export MACRO_PLACE_HALO = 20 20
export PDN_TCL          = $(HERE)/pdn.tcl
export GLOBAL_CONNECT_TCL = $(HERE)/global_connect.tcl
export GND_NETS_VOLTAGES = VSS 0
export SKIP_FLOORPLAN_REPAIR_TIMING = 1
export SKIP_REPAIR_TIE_FANOUT = 1
export TNS_END_PERCENT  = 0
export LEC_CHECK        = 0
export SKIP_REPORT_METRICS = 1
export INFER_CLKGATES   = 1
export INFER_CLKGATES_MIN_NET_SIZE = 8
export POS_CLKGATE_AND_PORTS = sg13g2_lgcp_1 GATE:CLK:GCLK
