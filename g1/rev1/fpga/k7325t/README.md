# Our chip on a Kintex-7 325T board

The whole rev 1 chip (CVA6, NPU2, image block, display, camera, USB) on the OpenSourceSDRLab
XC7K325T board. The board's 1 GB of DDR3 takes the place of the two HyperBus chips, through
[LiteDRAM](https://github.com/enjoy-digital/litedram); the picture goes to an HDMI screen.
Nothing in `rtl/` is changed for it: the chip's own 64-bit memory port (`HYPERRAM = 0`) is used.

**Status: works in simulation, and builds completely with open tools, at 31 MHz in place of 48. It has never run on a
board.**

| File | What |
| --- | --- |
| `g1r1_litedram.sv` | bridge from the chip's memory port (64 bits) to LiteDRAM (100 MHz, 256 bits) |
| `g1r1_hdmi.sv` | keeps the chip's 640 x 400 picture and sends it as standard 640 x 480 at 60 Hz, DVI codes |
| `aurora_k7_top.sv`, `k7_cells.v`, `pins.xdc` | the board: clocks, resets, pins |
| `litedram.yml` | memory controller settings (two MT41K256M16, as in LiteX-Boards) |
| `sim/` | tests, and a simulation of the whole chip on LiteDRAM's DDR3 model |
| `setup.sh`, `synth.sh`, `route.sh` | the build with open tools, in this order |
| `vivado.tcl` | the build with AMD's tool. Not run yet |

## The chip's clock

The chip on the glasses runs at 48 MHz. Here it runs at 31 MHz, because the open tools do not reach 48. USB keeps its own
48 MHz. `MHZ=` before `software.sh`, `sim.sh` and `synth.sh` sets another whole number from 24 to 48; for Vivado change
the 31 in `aurora_k7_top.sv` and `k7_cells.v`. Nothing in `rtl/` or `sw/` changes.

## Results

Chip at 31 MHz, 2027-01-01:

| Check in simulation | Result |
| --- | --- |
| Bridge alone, 5 clock ratios with restarts in the middle of work | about 150,000 writes and 246,000 reads, 0 errors |
| Bridge with the restart protection taken out | fails, as it should |
| Reading in a row | 235 MB/s (358 at 48 MHz; the glasses' RAM chips: about 96 MB/s) |
| First answer | 11 chip clocks, 355 ns. LiteDRAM's model, not a real board |
| HDMI block, chip at 31, 24 and 48 MHz | 0 wrong pixels. About 39 new pictures a second at 31 MHz, the screen gets 60 |
| Self-test parts 1, 2 and 4, USB at its own 48 MHz | pass; USB sends 9.2 Mbit/s |
| Aurora OS (Linux 6.12), SD card as the only storage | the boot ROM loads and accepts it, screens right, NPU self test passes, powers off; a saved file is there after the next start. Linux is ready after 4.8 s, 3.0 s at 48 MHz |

Build with open tools (Yosys with slang, nextpnr with its static placer, prjxray). Every clock is fast enough:

| Clock after wiring | Needed | Seed 6 | Seed 2 |
| --- | --- | --- | --- |
| Chip | 31 MHz | 40.3 MHz | 37.1 MHz |
| USB | 47.9 MHz | 151 MHz | 152 MHz |
| DDR3 side | 100 MHz | 107 MHz | 109 MHz |
| Pixels | 25.2 MHz | 123 MHz | 111 MHz |

Used: 114,033 logic sites (55 %), 48,711 flip-flops (11 %), 132 multipliers (15 %), 178 block RAMs of 36 Kb (40 %, 120 of
them for the HDMI picture).

nextpnr's delays for this FPGA do not come from AMD, so treat all clock numbers as estimates; that is why the chip gets
a margin. At 48 MHz two builds reached only 35.1 and 34.8 MHz; the longest path runs from CVA6's instruction fetch to the
instruction cache tags and is mostly wire.

## How to run

```
make build/cva6.f                            # in g1/rev1, as for the simulation
fpga/k7325t/setup.sh                         # tools to /work, and the two LiteDRAM cores
fpga/k7325t/software.sh                      # boot ROM, self-tests and device tree for 31 MHz, in build/fpga/sw
fpga/k7325t/test.sh                          # bridge and HDMI alone
fpga/k7325t/sim.sh                           # the whole chip: build/g1r1sim-ddr, used like build/g1r1sim
make linux; fpga/k7325t/sdcard.sh            # the SD card with Aurora OS, build/fpga/sw/sdcard.img
fpga/k7325t/boot.sh                          # Aurora OS with that card, started twice, about 3.5 hours
fpga/k7325t/boot.sh card                     # the whole start from the card, about 5 hours
docker run --rm -v $REPO:$REPO openroad/orfs $REPO/g1/rev1/fpga/k7325t/synth.sh     # 1.5 hours
PNR="--placer static" fpga/k7325t/route.sh 6         # 45 minutes; ends with build/fpga/seed6.bit
```

nextpnr's usual placer (heap) is far slower on this design and gave a worse placement; use `static`.

## The board

Loading works from macOS, Linux or Windows with openFPGALoader, which lists this board (not tried here):
`openFPGALoader -b opensourceSDRLabKintex7 build/fpga/seed6.bit`.

Storage is the SD card (boot source 1); there is no eMMC, so the board's device tree puts the card in its place,
also for `/data`. The boot ROM takes about 13 s to load and check Aurora OS from it (measured: 32 clocks per byte). Buttons: reset, volume up, volume down, home, enter. Console: the
board's USB serial port, 115200 baud. LEDs 4 to 7: picture on, chip running, memory ready, memory fault.
The device tree for the board is `build/fpga/sw/board.dtb`: the chip's clock, and the picture on HDMI.

Header J1, in the order of LiteX-Boards' pin list, 3.3 V. **Compare with the maker's drawing before wiring anything.**

| J1 | FPGA pin | Signal |
| --- | --- | --- |
| 0 | H14 | `cam_xclk` |
| 1 | H12 | `cam_pclk` |
| 2 | H11 | `cam_vsync` |
| 3 | F14 | `cam_href` |
| 4 | G14 | `cam_data[0]` |
| 5 | F13 | `cam_data[1]` |
| 6 | G12 | `cam_data[2]` |
| 7 | F12 | `cam_data[3]` |
| 8 | G11 | `cam_data[4]` |
| 9 | F10 | `cam_data[5]` |
| 10 | F8 | `cam_data[6]` |
| 11 | A8 | `cam_data[7]` |
| 12 | F9 | `cam_scl` |
| 13 | B9 | `cam_sda` |
| 14 | D8 | `modem_tx` |
| 15 | A9 | `modem_rx` |
| 16 | E13 | `modem_rts_n` |
| 17 | C9 | `modem_cts_n` |
| 18 | E10 | `usb_dp` |
| 19 | B11 | `usb_dm` |
| 20 | E11 | `disp_sck` |
| 21 | C11 | `disp_cs_n` |
| 22 | D10 | `disp_d[0]` |
| 23 | C13 | `disp_d[1]` |
| 24 | D9 | `disp_d[2]` |
| 25 | A14 | `disp_d[3]` |
| 26 | D11 | `disp_dir` |
| 27 | D14 | `i2s_bclk` |
| 28 | E12 | `i2s_lrclk` |
| 29 | B12 | `i2s_sdo` |
| 30 | C12 | `mem_uart_tx` |

## Still open

- 48 MHz. First try: Vivado, whose free Basic licence covers this FPGA.
- Linux uses 112 MB of the 1 GB. The rest needs only a larger `memory` entry in the device tree, but the DMA pools stay where they are.
- Real SD cards: the simulation has only a model of one. The card's size must be over 2 GB (SDHC or SDXC).
- The debug port (JTAG) is tied off, because the bridge cannot see a restart that the debugger makes.
- LiteDRAM measures the DDR3 delays on the real board. The simulation model has no delays, so only a board can test that.
