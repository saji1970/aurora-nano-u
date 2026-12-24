# Vivado batch build of the Aurora G1 rev 0 "bram" image for Arty A7-100T.
#   cd g1 && make fpga-files && vivado -mode batch -source fpga/arty-a7/build.tcl
set g1 [file normalize [file dirname [info script]]/../..]
create_project -in_memory -part xc7a100tcsg324-1
foreach f {
  rtl/core/g1_rv32ima_core.v rtl/bus/g1_bus_decoder.v rtl/periph/g1_bootrom.v
  rtl/periph/g1_clint.v rtl/periph/g1_uart16550.v rtl/periph/g1_uart_phy.v
  rtl/periph/g1_syscon.v rtl/periph/g1_plic.v rtl/periph/g1_audio.v rtl/npu/g1_npu.v ../rtl/an_mv_engine.v rtl/gpu/g1_gpu_slot.v
  rtl/modem/g1_modem_ss.v rtl/modem/g1_nr_pss.v rtl/modem/g1_nr_fft.v rtl/modem/g1_nr_sss.v rtl/modem/g1_baseband_slot.v
  rtl/mem/g1_sram.v rtl/aurora_g1_soc.v fpga/arty-a7/g1_arty_top.v
} { read_verilog $g1/$f }
read_xdc $g1/fpga/arty-a7/arty-a7-100t.xdc
# boot ROM and firmware images (made by `make fpga-files`)
add_files $g1/build/bootrom.hex $g1/build/tests.hex
synth_design -include_dirs $g1/rtl/modem -top g1_arty_top -part xc7a100tcsg324-1
opt_design; place_design; route_design
report_utilization -file $g1/build/arty_utilization.rpt
report_timing_summary -file $g1/build/arty_timing.rpt
write_bitstream -force $g1/build/aurora_g1_arty.bit
