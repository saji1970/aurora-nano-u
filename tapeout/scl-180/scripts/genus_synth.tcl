# Aurora-Nano-U synthesis for SCL 180 nm with Cadence Genus (on the ChipIN
# EDA grid). Needs the SCL PDK: fill in the four paths marked SCL_PDK below.
# Run:  genus -f genus_synth.tcl -log genus.log
set SCL_PDK      "<path to SCL 180 nm PDK>"              ;# SCL_PDK
set STD_LIB_SS   "$SCL_PDK/<stdcell>/liberty/<ss corner>.lib"   ;# SCL_PDK
set IO_LIB_SS    "$SCL_PDK/<iocell>/liberty/<ss corner>.lib"    ;# SCL_PDK
set TECH_LEF     "$SCL_PDK/<tech>.lef <stdcell>.lef <iocell>.lef" ;# SCL_PDK

set_db init_lib_search_path [list .]
set_db library [list $STD_LIB_SS $IO_LIB_SS]
set_db lef_library $TECH_LEF

set RTL ../../../rtl
read_hdl -v2001 [list $RTL/an_spi_slave.v $RTL/an_mv_engine.v $RTL/aurora_nano_u.v \
                      ../rtl/aurora_nano_u_scl_chip.v]
# The placeholder pad modules must be replaced by SCL I/O cells before this
# step (see rtl/aurora_nano_u_scl_chip.v); do not read scl_pad_stubs.v.
elaborate aurora_nano_u_scl_chip
check_design -unresolved

read_sdc ../constraints/aurora_nano_u_scl.sdc
set_db syn_generic_effort medium
set_db syn_map_effort     high
set_db syn_opt_effort     high

syn_generic
syn_map
syn_opt

file mkdir reports outputs
report_area   > reports/area.rpt
report_timing > reports/timing.rpt
report_qor    > reports/qor.rpt
write_hdl     > outputs/aurora_nano_u_scl_chip_netlist.v
write_sdc     > outputs/aurora_nano_u_scl_chip.sdc
