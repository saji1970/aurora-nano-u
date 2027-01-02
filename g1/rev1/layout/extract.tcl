# openroad -exit layout/extract.tcl: resistance and capacitance of every drawn wire of ODB, to OUT (SPEF,
# for layout/timing.tcl and the lists after it), without waiting for the rest of the flow
read_db $::env(ODB)
define_process_corner -ext_model_index 0 X
extract_parasitics -ext_model_file $::env(PLATFORM_DIR)/rcx_patterns.rules
write_spef $::env(OUT)
