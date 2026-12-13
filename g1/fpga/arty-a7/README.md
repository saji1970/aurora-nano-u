# Aurora G1 rev 0 on the Arty A7-100T

Status: **written, not yet run on a board.** The design maps to Xilinx 7-series in
Yosys (`make synth`: about 5,600 LUTs, 3,000 flip-flops, 12 DSPs, 65 block RAMs out of the
XC7A100T's 63,400 LUTs). A Vivado run and a board test are the next steps.

## Block-RAM build (bare-metal self test)

* Board: Digilent Arty A7-100T (about $300).
* Clock: 100 MHz in, 50 MHz SoC clock from an MMCM.
* Memory: 256 KB block RAM at `0x8000_0000`, preloaded with `build/tests.hex`.
* Console: USB-UART, 115200 8N1. LEDs show GPIO; all four light when the self test passes.

```
cd g1
make fpga-files                                  # boot ROM + firmware hex files
vivado -mode batch -source fpga/arty-a7/build.tcl
# program build/aurora_g1_arty.bit, open the serial port at 115200, press RESET
```

## Linux build (next step)

Linux needs the board's 256 MB DDR3. The plan, all open-source:

1. Generate a LiteDRAM controller for the Arty (`litedram_gen` with the Arty DDR3
   settings: MT41K128M16, A7DDRPHY, 100 MHz controller clock) with a native or
   Wishbone user port.
2. A small bridge from the G1 DRAM port (`mem_req/addr/we/be/wdata/ack/rdata`) to that
   port, with a clock-domain crossing if the SoC stays at 50 MHz.
3. A UART loader in the boot ROM (strap on `sw[0]`) that receives the Linux `Image`
   and the device tree from the PC, then jumps the same way as in simulation.
