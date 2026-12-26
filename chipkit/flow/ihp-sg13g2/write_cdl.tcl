# ChipKit: CDL netlist of the routed design, for LVS.
#   RESULTS=<orfs results dir> OUT=<file.cdl> BONDPAD=<bondpad.cdl> openroad -no_init -exit write_cdl.tcl
set P $::env(ORFS)/flow/platforms/ihp-sg13g2
read_db $::env(RESULTS)/6_final.odb
write_cdl -include_fillers -masters [list $P/cdl/sg13g2_stdcell.cdl $P/cdl/sg13g2_io.cdl $::env(BONDPAD)] $::env(OUT)
exit
