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
        $(foreach s,512x32 512x8 256x8 256x16,RM_IHPSG13_2P_$(s)_c2_bm_bist)

export SYNTH_HDL_FRONTEND = slang
export VERILOG_FILES    = $(addprefix $(REV1)/,layout/ihp130_cells.v $(shell cat $(REV1)/build/layout/rtl.txt))
export SYNTH_SLANG_ARGS = -f $(REV1)/build/layout/cva6.f -D AURORA_IHP130 -D AURORA_IHP130_SRAM --allow-use-before-declare --ignore-initial
export VERILOG_TOP_PARAMS = BOOTROM_FILE {"$(REV1)/build/bootrom.hex"}
export SDC_FILE         = $(REV1)/layout/constraint.sdc

export ADDITIONAL_LEFS  = $(foreach m,$(SRAMS),$(SRAMDIR)/lef/$(m).lef)
export ADDITIONAL_GDS   = $(foreach m,$(SRAMS),$(SRAMDIR)/gds/$(m).gds)
export ADDITIONAL_LIBS  = $(foreach m,$(SRAMS),$(SRAMDIR)/lib/$(m)_typ_1p20V_25C.lib)

export SYNTH_HIERARCHICAL = 1
export SYNTH_MEMORY_MAX_BITS = 70000

export CORE_UTILIZATION = 55
export PLACE_DENSITY    = 0.60
export MACRO_PLACE_HALO = 20 20
export PDN_TCL          = $(REV1)/layout/pdn.tcl
export GLOBAL_CONNECT_TCL = $(REV1)/layout/global_connect.tcl
export GND_NETS_VOLTAGES = VSS 0
