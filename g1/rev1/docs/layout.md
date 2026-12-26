# Trial layout in 130 nm

How big, how fast and how expensive the chip would be in IHP's 130 nm process, from
a real layout made with free tools instead of a comparison with other chips. This is
a trial: it has no pad ring, its fine wiring is planned but not drawn, and it is **not ready to
send to a factory**.

## Result

![Layout](img/layout-130nm.png)

| | |
| --- | --- |
| Size without pads | 4.88 x 4.88 mm = 23.8 mm2 |
| Size with pads, estimate | about 5.5 x 5.5 mm = 30 mm2 |
| Transistors | 8.9 million (5.0 in cells, 3.9 in memory blocks) |
| Cells | 500,000, of which 63,828 flip-flops, and 2,259 clock switches |
| Speed, typical chip | 72 MHz |
| Speed, slow and hot chip | 46 MHz |
| Power of the chip's core at 50 MHz | about 0.12 W; 0.33 W without the clock switches |
| Wiring | planned (global routing): 44 m of wire in the round before, as crowded now: about 170 tight spots at memory pins for the fine wiring to solve |
| Price of 20 bare chips | about EUR 30,000 to 45,000 |

The price is 30 mm2 at [IHP's price for open-source
designs](https://www.ihp-microelectronics.com/services/research-and-prototyping-service/mpw-prototyping-service/low-cost-open-source-mpw-access-1):
EUR 1,500 per mm2 in SG13CMOS, EUR 1,000 if all customers together order more than
150 mm2. Package and board come on top. The layout uses SG13G2 cells, where the
price is about EUR 2,800 per mm2 (about EUR 84,000). SG13CMOS is described as the
same without the fast bipolar transistors, which we do not use, but that our cells,
memory blocks and pads are offered there still has to be confirmed by IHP.

What the figures rest on:

- **Size.** The square holds the CPU, all our blocks and 28 ready-made memory blocks,
  49 % filled. The pads and the edge add about 0.3 mm on every side (IHP's open pads
  are 180 um deep, the bond pads 70 um), an estimate, since the pad ring is not laid out.
- **Speed.** Static timing analysis (OpenSTA) with IHP's library files. "Typical" is
  1.20 V at 25 C, "slow" is a chip with slow transistors at 1.08 V and 125 C.
  A chip sold as 50 MHz has to reach it in the slow case.
- **Transistors.** Counted from IHP's own transistor netlists of every cell and memory
  block in the layout.
- **Power.** Typical chip, with how often every flip-flop changed and every clock switch
  and memory block was on taken from a simulation of the finished gates running the CPU, memory, interrupt
  and NPU tests (`layout/power.tcl`). A program that keeps the NPU, camera and image block
  busy all the time takes more. Without pads, RAM chips or modem.

## What we learned

1. **Clock switches cut the power by 65 %.** Without them every flip-flop got a clock edge
   in every cycle, needed or not, and that was nearly all the power. Now each group of 8 or
   more flip-flops that keeps its value has its clock switched off (`INFER_CLKGATES`): 82 %
   of all flip-flops, and on average only 20 % get the clock in the tests. It also saved
   60,000 cells, since these flip-flops no longer need a "keep the old value" circuit each,
   and cost no speed.

   | mW at 50 MHz | before | with switches |
   | --- | --- | --- |
   | Flip-flops | 164 | 33 |
   | Clock wiring and its buffers | 130 | 50 |
   | Memory blocks | 15 | 15 |
   | Logic | 16 | 16 |
   | Together | 325 | 115 |

   Next: switch off whole blocks (camera, image, NPU, USB) at the top of the clock tree, and
   stop the USB and image memories from being read in every clock, needed or not.
2. **The slowest path** goes from the address translation through the data cache, the
   store and commit stage, a pipeline flush and the instruction cache to the next
   program counter: about 70 gates in one cycle. A register between data cache and
   commit stage would shorten it.
3. **Small memories cost a lot as flip-flops.** The 2 KB packet buffer of the USB port alone took
   2.2 mm2. Moving it and three buffers of the image block into IHP's two-port memory
   blocks saved 2.9 mm2. The NPU's weight memory (1 KB, most of the NPU's
   1.4 mm2) is the next candidate; it needs one more clock per read.
4. **Where the memory blocks sit decides a lot.** The flow's own placer stacked them
   so tightly that their wires did not fit, and the chip reached only 46 MHz in the slow
   case before any wires. Placed by hand along the edges (`layout/macros.tcl`), the wires fit and it
   reached 50 MHz. (That round also asked for less hold margin, which removed most of 48,000 delay cells.)
5. **Room to shrink.** Half of the square is free, and the wires use only a fifth of their
   lanes. This layout kept the square of the round before for a fair comparison. Every mm2 saved is EUR 1,000 to 1,500.

## Checks

- `make test-ihp` runs the 123 hardware checks on the chip as it goes into the
  layout, with IHP's models of the memory blocks: all pass.
- `layout/gatesim.sh` runs the same checks on the gates that synthesis made, with
  every cell's function from IHP's library file: all pass, in exactly
  as many clocks as the original design (1,044,253, 4,564,152 and 3,328,718 for the three
  parts), and with the same picture on the projector. This also checks synthesis itself. It has no
  delays: a switch is simulated as "take the new value only if enabled", and the switch
  cell's own timing is checked by the timing analysis.
- `layout/same.py` compares the netlist after synthesis with the one after placement,
  clock tree and timing repair, looking through buffers and inverters. All 399,177
  logic cells, memory blocks and outputs have the same function and the same sources.
  With one cell rewired on purpose (`--break`) it reports exactly that cell. The
  flow's own equivalence check does not know the memory blocks, and without them
  finished without comparing anything.
- Not checked: a simulation with the real delays, design rules, and layout against
  netlist. Those come with the fine wiring.

## Before a factory could make it

| Step | State |
| --- | --- |
| Fine wiring, design rules, layout against netlist | wires planned, not drawn |
| Pad ring with the real pads and pin order; 1.8 V use confirmed by IHP | pads simulated, see [package.md](package.md) |
| Clock generator (PLL) or an outside clock; power-on reset | not started |
| Scan chains or another way to test each chip | not started |
| 50 MHz in the slow case | 46 MHz; one more repair round after wiring, or shorten the slowest path |
| Simulation of the finished gates | done without delays |

## How to run it

```
make SRC=/work test-ihp          # hardware checks with IHP's memory models
layout/run.sh synth; layout/gatesim.sh   # self test on the finished gates, about 1.5 hours
layout/run.sh cts                # synthesis to clock tree, about 2 hours on 4 cores
layout/run.sh route              # wiring; the fine wiring takes many hours
```

`layout/config.mk` holds the settings, `layout/constraint.sdc` the clocks,
`layout/timing.tcl` measures the speed in one corner, `layout/netlist.tcl` with
`layout/transistors.py` and `layout/same.py` count and compare.
The boot ROM's contents go in as logic (`layout/rtl.py`), the
CPU's register files are flip-flops, the caches are IHP SRAM (`layout/ihp130_sram.sv`).
