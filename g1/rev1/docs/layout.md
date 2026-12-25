# Trial layout in 130 nm

How big, how fast and how expensive the chip would be in IHP's 130 nm process, from
a real layout made with free tools instead of a comparison with other chips. This is
a trial: it has no pad ring, its fine wiring is not drawn, and it is **not ready to
send to a factory**.

## Result

@RESULT@

What the figures rest on:

- **Size.** The square holds the CPU, all our blocks and 28 ready-made memory blocks,
  56 % filled. The pads and the edge add about 0.3 mm on every side (IHP's open pads
  are 180 um deep, the bond pads 70 um), an estimate, since the pad ring is not laid out.
- **Speed.** Static timing analysis (OpenSTA) with IHP's library files. "Typical" is
  1.20 V at 25 C, "slow" is a chip with slow transistors at 1.08 V and 125 C.
  A chip sold as 50 MHz has to reach it in the slow case.
- **Transistors.** Counted from IHP's own transistor netlists of every cell and memory
  block in the layout.
- **Power.** The tool's own guess of how busy the logic is, so take it as the power of
  an idling chip with the clock running. Without pads, RAM chips or modem.

## What we learned

1. **The clock takes nearly all the power.** Every flip-flop gets a clock edge in every
   cycle, needed or not. Switching the clock off for blocks that have nothing to do
   (clock gating) is the first thing to add for a battery device.
2. **The slowest path** goes from the address translation through the data cache, the
   store and commit stage, a pipeline flush and the instruction cache to the next
   program counter: about 70 gates in one cycle. A register between data cache and
   commit stage would shorten it; everything else is faster.
3. **Small memories cost a lot as flip-flops.** The 2 KB packet buffer of the USB port alone took
   2.2 mm2. Moving it and three buffers of the image block into IHP's two-port memory
   blocks saved 2.9 mm2. The NPU's weight memory (1 KB, most of the NPU's
   1.4 mm2) is the next candidate; it needs one more clock per read.
4. **Hold times.** The tool put in 48,000 delay cells (6 % more area), because we
   asked for 0.25 ns of safety there too. A smaller margin saves most of them.

## Checks

- `make test-ihp` runs the 123 hardware checks on the chip as it goes into the
  layout, with IHP's models of the memory blocks: all pass.
- `layout/same.py` compares the netlist after synthesis with the one after placement,
  clock tree and timing repair, looking through buffers and inverters. All 460,729
  logic cells, memory blocks and outputs have the same function and the same sources.
  With one cell rewired on purpose (`--break`) it reports exactly that cell. The
  flow's own equivalence check does not know the memory blocks, and without them
  finished without comparing anything.
- Not checked: that synthesis itself is right (a simulation of the finished gates),
  design rules, and layout against netlist. Those come with the fine wiring.

## Before a factory could make it

| Step | State |
| --- | --- |
| Fine wiring, design rules, layout against netlist | not started |
| Pad ring with the real pads and pin order; 1.8 V use confirmed by IHP | pads simulated, see [package.md](package.md) |
| Clock generator (PLL) or an outside clock; power-on reset | not started |
| Scan chains or another way to test each chip | not started |
| 50 MHz in the slow case | see the table |
| Simulation of the finished gates | not started |

## How to run it

```
make SRC=/work test-ihp          # hardware checks with IHP's memory models
layout/run.sh cts                # synthesis to clock tree, about 3 hours on 4 cores
layout/run.sh route              # wiring
```

`layout/config.mk` holds the settings, `layout/constraint.sdc` the clocks,
`layout/timing.tcl` measures the speed in one corner, `layout/netlist.tcl` with
`layout/transistors.py` and `layout/same.py` count and compare.
The boot ROM's contents go in as logic (`layout/rtl.py`), the
CPU's register files are flip-flops, the caches are IHP SRAM (`layout/ihp130_sram.sv`).
