# openroad -exit layout/groute.tcl: plans the wires of stage ODB as a trial and says how crowded they are
read_liberty $::env(PLATFORM_DIR)/lib/sg13g2_stdcell_typ_1p20V_25C.lib
read_db $::env(ODB)
source $::env(PLATFORM_DIR)/setRC.tcl
set_global_routing_layer_adjustment Metal2-TopMetal2 0.05
set_routing_layers -signal Metal2-TopMetal2
global_route -congestion_report_file $::env(OUT)/congestion.rpt -congestion_iterations 15 -allow_congestion -verbose
