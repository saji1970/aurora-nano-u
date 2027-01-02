# The whole chip with its pad ring, on top of layout/config.mk. Run with layout/run.sh.
include $(REV1)/build/layout/config.mk
export DESIGN_NAME      = g1r1_chip
export DESIGN_NICKNAME  = g1chip
export VERILOG_FILES   += $(REV1)/rtl/g1r1_uart_line.sv $(REV1)/rtl/g1r1_reset.sv $(REV1)/rtl/g1r1_chip.sv
export SDC_FILE         = $(REV1)/layout/chip.sdc
export FOOTPRINT_TCL    = $(REV1)/layout/footprint.tcl
export DONT_BUFFER_PORTS = 1
# 70 um for the seal ring, 70 um bond pads, 180 um pads, 45 um for the core's supply ring
export CORE_UTILIZATION =
export DIE_AREA         = 0 0 5681.76 5685.12
export CORE_AREA        = 365.76 366.66 5316.00 5318.46
# The library files of the pads say what they do, so the logic translation used output
# pads as strong buffers in the middle of the CPU. Only the pads we place ourselves count.
export DONT_USE_CELLS  += sg13g2_IOPad*
# Scan chains and memory self test: join their wires
export PRE_SYNTH_TCL    = $(REV1)/layout/scan.tcl
export PRE_CTS_TCL      = $(REV1)/layout/clock_ends.tcl
export PRE_GLOBAL_ROUTE_TCL = $(REV1)/layout/before_wires.tcl
export PRE_DETAIL_ROUTE_TCL = $(REV1)/layout/before_route.tcl
export POST_PDN_TCL = $(REV1)/layout/flat_power.tcl
# A few crowded spots are for the detailed router, which has more freedom than the plan
export GLOBAL_ROUTE_ARGS = -allow_congestion -congestion_iterations 15 -verbose
# The router takes hours: say how many rule violations are left after every round
export DETAILED_ROUTE_ARGS = -drc_report_iter_step 1
# Each round of the antenna repair in the wire plan takes up to an hour. Two bring 4,393 places down to about 160
export MAX_REPAIR_ANTENNAS_ITER_GRT = 2
# The drawn wires turned out up to 0.6 ns slower than the estimates before them: leave room for them (ns)
export SETUP_SLACK_MARGIN = 0.4
