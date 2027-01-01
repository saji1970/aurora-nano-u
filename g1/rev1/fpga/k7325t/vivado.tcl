# The same design with AMD's Vivado (the free Basic licence of 2026.1 covers this FPGA; Windows or Linux).
# NOT RUN YET. After setup.sh, make build/cva6.f and software.sh, in g1/rev1:
#   vivado -mode batch -source fpga/k7325t/vivado.tcl
set O build/fpga
create_project -in_memory -part xc7k325tffg676-2
set f [open build/cva6.f]; set inc {}; set def {}; set src {}
foreach l [split [read $f] "\n"] {
  set l [string trim $l]
  if {[string match "+incdir+*" $l]} { lappend inc [string range $l 8 end] } \
  elseif {[string match "+define+*" $l]} { lappend def [string range $l 8 end] } \
  elseif {$l ne "" && ![string match "//*" $l] && ![string match "-*" $l]} { lappend src $l }
}
read_verilog -sv $src
foreach x [split [exec make -s print-rtl]] { if {[string match *.sv $x]} { read_verilog -sv $x } else { read_verilog $x } }
read_verilog -sv {rtl/g1r1_uart_line.sv fpga/k7325t/g1r1_litedram.sv fpga/k7325t/g1r1_hdmi.sv fpga/k7325t/aurora_k7_top.sv}
read_verilog [list fpga/k7325t/k7_cells.v $O/litedram_k7/gateware/litedram_k7.v $O/VexRiscv_Min.v]
foreach i [glob $O/litedram_k7/gateware/*.init] { file copy -force $i . }
read_xdc fpga/k7325t/pins.xdc
read_xdc $O/litedram_k7/gateware/litedram_k7.xdc
synth_design -top aurora_k7_top -include_dirs $inc -verilog_define $def
# groups of clocks that only meet in circuits made for it: chip, USB, screen, memory
set_clock_groups -asynchronous -group [get_clocks -of_objects [get_nets clk]] -group [get_clocks -of_objects [get_nets usb_clk]] -group [get_clocks -of_objects [get_nets {pclk bclk}]] -group [get_clocks -of_objects [get_nets uclk]]
opt_design; place_design; phys_opt_design; route_design
report_utilization -file $O/vivado-size.txt
report_timing_summary -file $O/vivado-timing.txt
set_property CFGBVS VCCO [current_design]; set_property CONFIG_VOLTAGE 3.3 [current_design]
write_bitstream -force $O/vivado.bit
