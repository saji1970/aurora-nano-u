# ChipKit sign-off timing: routed netlist + extracted parasitics, three corners.
#   RESULTS=<orfs results dir> SDC=<constraint.sdc> openroad -no_init -exit sta_signoff.tcl
set P $::env(ORFS)/flow/platforms/ihp-sg13g2
set R $::env(RESULTS)
foreach f {stdcell_slow_1p08V_125C io_slow_1p08V_3p0V_125C stdcell_typ_1p20V_25C io_typ_1p2V_3p3V_25C stdcell_fast_1p32V_m40C io_fast_1p32V_3p6V_m40C} {
  read_liberty $P/lib/sg13g2_$f.lib
}
define_scene slow -liberty [list $P/lib/sg13g2_stdcell_slow_1p08V_125C.lib $P/lib/sg13g2_io_slow_1p08V_3p0V_125C.lib]
define_scene typ  -liberty [list $P/lib/sg13g2_stdcell_typ_1p20V_25C.lib  $P/lib/sg13g2_io_typ_1p2V_3p3V_25C.lib]
define_scene fast -liberty [list $P/lib/sg13g2_stdcell_fast_1p32V_m40C.lib $P/lib/sg13g2_io_fast_1p32V_3p6V_m40C.lib]
read_db $R/6_final.odb
read_sdc $::env(SDC)
read_spef $R/6_final.spef
set_propagated_clock [all_clocks]
proc worst {c d} {
  set p [find_timing_paths -path_delay $d -scenes $c -group_path_count 1]
  if {[llength $p] == 0} { return "n/a" }
  return [format %.3f [expr {[[lindex $p 0] slack] * 1e9}]]
}
foreach c {slow typ fast} {
  puts "=== corner $c ==="
  puts "worst setup slack (ns): [worst $c max]"
  puts "worst hold slack (ns):  [worst $c min]"
  puts "setup violations: [llength [find_timing_paths -path_delay max -scenes $c -slack_max 0 -group_path_count 1000]]"
  puts "hold violations: [llength [find_timing_paths -path_delay min -scenes $c -slack_max 0 -group_path_count 1000]]"
}
puts "=== all corners ==="
report_clock_min_period
puts "=== worst setup path, slow corner ==="
report_checks -path_delay max -scenes slow -digits 3
puts "=== worst hold path, fast corner ==="
report_checks -path_delay min -scenes fast -digits 3
exit
