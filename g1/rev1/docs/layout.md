# Layout in 130 nm

How big, how fast and how expensive the chip would be in IHP's 130 nm process, from
a real layout made with free tools instead of a comparison with other chips. It is the whole
chip: CPU, all blocks, the stronger AI engine (NPU2) and the pads, with every wire drawn, seal ring and
metal fill. The layout file is finished and passes the [checks](#checks) we can run with free tools.

**The finished layout described here must not be made:** four memories of the CPU are missing in it ([lesson 30](#what-we-learned)),
and it could not start Linux. The layout is being made again with them.
We should not order this chip for other reasons either: a few things are still missing in the design itself, listed [below](#before-a-factory-could-make-it).

## Result

![Layout](img/layout-130nm.png)

| | |
| --- | --- |
| Size with pads and seal ring | 5.77 x 5.78 mm = 33.4 mm2 (5.68 x 5.69 mm without the ring) |
| Inside the pads | 24.5 mm2, 62 % filled |
| Transistors, without the pads | 13.3 million (5.8 in cells, 7.5 in memory blocks) |
| Cells | 599,000 without the 10,500 antenna diodes, of which 71,072 flip-flops, and 2,350 clock switches; 40 memory blocks |
| Speed, typical chip | 74.5 MHz |
| Speed, slow and hot chip | 48.2 MHz; 48 MHz is needed |
| Power inside the chip at 48 MHz | about 0.13 W in the self test, 0.16 W while the AI engine looks at a photo, without the pads |
| Wiring | 42 m of wire in four metal layers, no conflicts |
| Price of 20 bare chips | about EUR 33,000 to 50,000 |

**The AI engine did not make the chip bigger.** The ring of 156 pads sets the size of the square, and
half of it was free. The chip before had the same size without the engine. NPU2 takes 3.3 mm2
of that space, most of it memory blocks.

The price is 33.4 mm2 at [IHP's price for open-source
designs](https://www.ihp-microelectronics.com/services/research-and-prototyping-service/mpw-prototyping-service/low-cost-open-source-mpw-access-1):
EUR 1,500 per mm2 in SG13CMOS, EUR 1,000 if all customers together order more than
150 mm2. Package and board come on top. The layout uses SG13G2 cells, where the
price is about EUR 2,800 per mm2 (about EUR 94,000). SG13CMOS is described as the
same without the fast bipolar transistors, which we do not use, but that our cells,
memory blocks and pads are offered there still has to be confirmed by IHP.

What the figures rest on:

- **Speed.** Static timing analysis (OpenSTA) with IHP's library files and the resistance and
  capacitance of every drawn wire. "Typical" is 1.20 V at 25 C, "slow" is a chip with slow
  transistors at 1.08 V and 125 C. A chip sold as 48 MHz has to reach it in the slow case.
- **Transistors.** Counted from IHP's own transistor netlists of every cell and memory
  block in the layout.
- **Power.** Typical chip, with how often every flip-flop changed and every clock switch
  and memory block was on taken from a simulation of the finished gates running part 1 of the
  self test, and one photo through the AI engine (`layout/power.tcl`). Camera, image block and
  display working at the same time take more. How much the pads take depends on the board and is not known
  yet; the RAM chips and the modem come on top.

## What we learned

Points 1 to 5 come from the first layout, without pads and without NPU2.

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
6. **The RAM bus needed its own care.** Four faults showed only in the layout; every simulation
   had passed. All are fixed, and `layout/timing.tcl` now measures the bus at the pins.
   - The tool removed the 24 delay cells as useless buffers, so the RAM's clock left together
     with the data. They are now marked as not to be touched.
   - The data registers changed too late for the gate that picks the byte. Each now changes half
     a clock earlier.
   - A small gate drove two pads over up to 5 mm of wire, and the slowest data wire came up to 8 ns
     after the fastest. Every wire now has two strong buffers, one beside its pad.
   - The tool took the delayed RAM clock for a branch of the chip's own clock and slowed
     the clock of the whole chip by 10 ns to match (`layout/clock_ends.tcl`).

   | ns to spare, at the pins | fast chip | typical | slow |
   | --- | --- | --- | --- |
   | Writing: data steady before / after the RAM's clock (0.5 needed) | 1.1 / 6.1 | 2.7 / 4.3 | 5.7 / 1.1 |
   | Reading: spare before / after the delayed RWDS | 1.6 / 6.0 | 3.2 / 4.2 | 6.1 / 0.6 |

   The board's wires use up part of this. The slow case is tight, because the delay cells slow
   down with the chip: a chip to be made should have an adjustable delay.
7. **Timing repair needed 17 GB and never got anywhere** with NPU2 inside, since the analysis
   kept a path for every pair of clock switches. Without that correction it takes 5 GB and two
   minutes instead of 100.
8. **The AI engine's eight flat weight memories were in the way.** In two columns, their logic
   sat between them and about 6,100 wires had no way past. In one column at the edge, open to the
   middle, about 1,460 were left: the placer had filled the lanes between the memories with cells.
   With those lanes kept free of cells, and the rest packed a little looser, 188 were left, and
   the fine wiring solved those.
9. **The fine wiring looks hopeless for hours, then works.** It starts with every wire drawn and
   485,000 conflicts. After three rounds and four hours 247,000 were left, and a run stopped at that
   point looked like a failure. The fourth round brought it to 18,000 in 40 minutes, and an hour
   and a half later there were none. The last 450 sat in one
   lane of 0.12 mm between two cache memories, which the placer had filled with 1,300 cells: the next
   layout should keep the lanes of the cache free too.
10. **Comparing the finished layout with the design found what no other check had.** Every wire was
   drawn without a conflict, and still the memory cells of the AI engine's eight flat memories had no
   power: their second supply pin sat between two power straps (`layout/flat_power.tcl` adds one).
   And the clock tree had put 71 delay cells between the pads and their bond wires, where they would
   have worked against the clocks coming in (`layout/clock_ends.tcl` keeps them out).
11. **With the real wires, data arrived too early at 405 flip-flops**, by up to 0.5 ns. That is worse
   than being too slow: such a chip fails at every speed. `layout/eco.tcl` puts 433 delay cells in
   front of them. `layout/setup.tcl` shortens the paths that are too slow, with estimated wires made
   12 % slower so that they match the drawn ones; aiming for a large margin instead got stuck on
   one path. Both keep all other wires.
12. **IHP's own fill program left too little metal.** The factory polishes every layer flat, which
   only works when 35 to 60 % of it is metal. Between our wires IHP's squares reach 15 %.
   `layout/fill.py` packs smaller pieces closer and reaches it on every layer.
13. **All paths that were too slow after that went through one chain of gates**, from a memory block
   of the data cache to the CPU's performance counters. Stronger gates alone (`layout/stronger.tcl`,
   which measures every try with the real wires) were not enough. Giving the counters their clock
   0.6 ns later, and that memory block earlier, was. A register in front of the counters is
   the better cure for the next version of the design.
14. **New cells must not push the old ones aside.** The placer made room for 321 new cells by moving others,
   some by up to 0.16 mm, which is probably what brought new early paths into the AI engine. `layout/eco.tcl` now holds every
   old cell in place; the new ones look for a free spot nearby.
   It also extends the route plan where an older change had left a pin just outside it: the router gives
   up at such a pin even when its wire is complete.
15. **One memory sat on the edge of the router's squares.** The router works in squares of 50.4 um. The pins of
   one weight memory lay exactly on such an edge, and every later change of the wiring stopped there. Drawing that
   memory's 197 wires afresh got past it (`REWIRE` in `layout/eco.tcl`); the last 150 conflicts then took 25 more rounds.
   The next layout should shift that memory by a few micrometres.
16. **While the wires are being etched they collect charge**, which can break the transistor they end at. Diodes
   lead it away. Three pins were still over IHP's limit after every automatic repair, because the router could not
   put a diode where it helps: on the same piece of the same metal layer. All three ended in long wires through the empty lanes between
   the memories, so `layout/diode.tcl` puts a diode straight under each wire, joined by one contact. No wire changed.
17. **OpenROAD's speed repair broke three parts of the design.** After the wiring, it swapped the inputs of some gates and added
   buffers at the same time, and left one input of three gates (two in the floating-point unit, one in the data cache) on
   the wrong wire. The chip would have calculated wrongly. The usual layout check (LVS) had shown 0 differences, because it compares
   the drawing with OpenROAD's own database, where the mistake already was. Only `layout/same.py`, which compares with the
   original design, sees it. It now has to run after every step that changes cells, and `layout/setup.tcl` no longer
   swaps inputs. `CONNECT` in `layout/eco.tcl` put the three back.
18. **A small change needs only a small part of the chip.** Drawing six short wires again took the whole chip into memory and
   stopped at the memory of lesson 15, which has nothing to do with them. `layout/window.tcl` cuts out the surroundings, wires them in
   a minute and puts back only the wires that changed: these six, and no other.
19. **The voltage drop first looked far too good.** The tool took 505 supply strips all over the chip for perfect sources and found
   11 mV at worst and almost nothing on average. The current really comes in at 9 pads. `layout/ir.tcl` now says so, and finds 17 mV at worst and 7 mV on average.
20. **Look at the wire plan before the hours of fine wiring.** The second layout, with the test circuits, had 39 % more wire. After the
    clock tree the plan was short of 2,407 wire places (`layout/groute.tcl`, "Wire Ovf"); a layout with 188 had been wired without
    trouble, one with 1,179 got stuck. The shortage was in a few lanes between memory blocks, not over the chip. The first AI engine's
    weights in a memory block, wide gaps in the cache's rows and the cache's tag blocks in one column brought it to 50 without a larger chip.
21. **A good wire plan is not enough: no cells behind the memory blocks.** The fine wiring of that plan stopped improving at about 7,000 conflicts,
    nearly all at the corners of memory blocks. The placer had put logic into the lanes, along the blocks and into the 12 um
    strips at the edge of the core, and all its wires had to squeeze past the corners. Now all these places are closed for cells during the placement
    (`layout/macros.tcl`). The rest of the chip gets fuller, 66 % instead of 59 %, but the wires got 6 % shorter and the shortage fell to 0.06.
22. **Open the closed lanes again before the clock tree** (`layout/clock_ends.tcl`). Otherwise the clock tree's and the antenna repair's few new cells
    find no spot, and both steps stop. The strips all round the core must be open while the clock tree is built: with them closed, the tool
    put its buffers far away and needed 20 m more wire.
23. **Order the test chains in narrow columns.** Going up and down in columns of 100 um, the chains took 3.4 m of wire, in columns of 25 um 1.5 m (`layout/scan.py`).
24. **Repair antennas in the wire plan already**, although it takes an hour per round: bridges and diodes removed about 95 % of the places
    before any wire was drawn.
25. **Save the wiring after every round** (`layout/snapshots.tcl`). The fine wiring takes about eight hours and the router saves
    only at the end; a restart of the computer in the third hour lost all of it. Going on from a saved round works (tried on a small
    chip), best from the fourth round on, because the first three redo all wires and are skipped when wires are already there.
    The last rounds take only seconds each, and every copy is 1 GB: `run.sh` keeps the newest two, or the disk is full within minutes.
26. **When the last conflicts sit in a few spots, cure the cause in the floorplan.** The second wiring of the new layout came from
    668,562 conflicts down to 3,137 in ten rounds and stayed there, two thirds of them in three spots of 0.15 mm. Leading wires around the spots
    (11,000 conflicts somewhere else) and pushing 21,000 cells apart (`layout/untangle.tcl`, 14,000) only moved the crowding, at two hours
    a try. Counting what was there took a minute and showed why: blocks that had nothing to do with the NPU2's picture memory filled the
    channel at its pins, the gap between its two columns carried 276 wires in 90 um, and two lanes above the data cache were not closed for cells.
    With these cured and a new placement the wiring went from 646,759 conflicts to 751 in ten rounds and to 16 in 26.

27. **A memory's pins must not lie on the edge of the router's squares.** The router works in squares of 7 x 7 grid cells of 7.2 um
    and moves the squares from round to round. The pins of the data cache's tag memories sit at y = 1886.20 to 1886.46 um, across the
    grid line at 1886.40. As soon as a square ends there and a conflict is left inside, the router stops ("does not have access
    point", DRT-1231): here three times in rounds 7 and 8. `layout/go_on.tcl` therefore starts again after round 6 as long as conflicts are left.
    Next time: shift such a memory by 0.3 um in `layout/macros.tcl`.
28. **The memories' clock is the cheapest repair.** Nearly all paths that were too slow with the real wires (93 of 95, up to 0.38 ns) started at the eight
    tag memories of the data cache, and the paths into them had 0.9 to 2.6 ns to spare. The clock tree had put 3 or 4 buffers in front of
    each just to slow their clock down. Taking 19 of them out cured these paths; 27 stronger cells did the rest.
29. **Try repairs with the real wires, not with estimates.** `layout/setup.tcl` expected -0.12 ns after its changes, the drawn wires gave
    -0.60 ns. One weak buffer on a long detour was worth 0.15 ns. With OpenSTA kept open and the SPEF read once, a change is tried in a second.
30. **Synthesis can leave out a whole memory and say nothing.** CVA6 keeps the memories of its shared TLB between `synthesis translate_off`
    and `translate_on`. Every simulation had them; in the gates there was a constant 0. The CPU would have hung at the first address
    translation, so no Linux. None of our checks could see it: the self test used no address translation, Linux had only run on
    the design before synthesis, and `layout/same.py` and LVS compare with what synthesis made. Found on 2 January 2027 by the trial in 7 nm.
    Now: IHP's blocks in `layout/ihp130_sram.sv`, part 8 of the self test (on the gates too), `layout/as_seen.py`, which takes out of
    the simulation what synthesis does not see, and `layout/empty.py`, which looks in the gates for parts that are
    only constants. On the old gates it finds these four among 725,616 cells, and nothing else.
31. **Look at the longest paths before the placement is final, and cut them in the design.** With the TLB memories at work, the path from the data
    cache's tags through the commit stage, the next fetch address and both TLBs was 2.7 ns too long after the clock tree, and the repair
    stopped at 0.7 ns. Three changes in the design brought it to 1.0 ns before any repair, more than days of resizing: the answer of an
    atomic instruction passes a register (one clock more for each), the shared TLB sees an instruction miss one clock later, and the interrupt
    controller finds the winner as a tree in 5 steps (proven equal with ABC; the tree and the proof are from the trial in 7 nm).

## Checks

- `make test-ihp` runs the hardware checks (183 in four parts) on the chip as it goes into the layout, with IHP's
  models of the memory blocks and without the lines that synthesis does not see: all pass.
- `layout/gatesim.sh` runs the self test on the gates that synthesis made, driven at the pads,
  with every cell's function from IHP's library file and IHP's models of the memory blocks: all
  three parts pass, in exactly as many clocks as the original design (1,953,390, 7,040,109 and
  3,772,098). One photo through NPU2 on the same gates gives all 300 scores as TensorFlow Lite. This also checks synthesis itself. It has no delays: a switch is simulated as
  "take the new value only if enabled", and the switch cell's own timing is checked by the
  timing analysis.
- `layout/same.py` compares the netlist after synthesis with the one after placement,
  clock tree and timing repair, looking through buffers and inverters. All 475,405
  logic cells, memory blocks and outputs have the same function and the same sources.
  With one cell rewired on purpose (`--break`) it reports exactly that cell. The
  flow's own equivalence check does not know the memory blocks, and without them
  finished without comparing anything.
- `layout/ring.sh`: the pad ring has 0 violations of IHP's minimum layout rules.
- **Same as the original design** (`layout/same.py`, on the finished layout): all 475,405 parts, 0 differences.
- **The drawing matches the netlist** (LVS, `layout/lvs.py`): 1,535,411 cells, 600,881 nets and 5,148,590 pins, 0 differences.
- **IHP's main design rules** (DRC, `layout/drc_tiles.py`, on the file with seal ring and fill): all 64 tiles, 0 violations. 2,151 places
  at the bond pads miss a recommendation (metal should leave a pad with an exit at least 7 um long), which is not a rule.
- **Antenna rule** (charge collected while the wires are etched): 0 violations.
- **Speed with the real wires**: no path is too slow in a slow, typical or fast chip. Data comes too early nowhere; two places in the
  slow chip keep 0.07 ns of the 0.10 ns that we want in reserve.
- **Metal and transistor share** of every layer (`layout/fill.py`): inside IHP's limits, over the whole chip and in every window of 800 um.
- **Voltage drop** (`layout/ir.tcl`), while the AI engine looks at a photo: at most 17 mV on the 1.2 V side and 10 mV on the ground side,
  2.2 % together. The slow case of the timing already allows for 10 %. Bond wires and the metal inside the pads are not
  in this figure. Neither are short peaks: it uses the average current.
- Not checked: a simulation with the real delays, IHP's extra rules beyond the main set, and
  IHP's own checks when a design is handed in.

## What changed since this layout

The finished layout above does not have these four parts. They are in the design now, tested in simulation and on
the gates, and go into the next layout.

**Clean start at power-on** (`rtl/g1r1_reset.sv`). The chip resets itself when the supply comes up, also if
the board's reset line is late or missing, and waits until the clock has run for 65,536 clocks (1.4 ms).
IHP's kit has no analog cell for this, so it is done with a counter kept in several codes that hardly ever agree by chance.
Synthesis once merged the third copy with the other two, since it only reorders their bits. Random values would then agree
once in 65,536 power-ons, not once in four thousand million, and the reset would be shorter. So each copy sits in a small
module of its own (`keep_hierarchy`; `keep` is not enough). The
board still needs its voltage supervisor for slow dips of the supply.

**Adjustable RAM delay** (`g1r1_quarter_delay` in `rtl/g1r1_hyperram.sv`). The RAM bus needs a delay of about a quarter clock, 5.2 ns, in
two places. Twelve delay cells gave that only near normal conditions. Now there are 31 cells with 32 settings
(before wiring, OpenSTA):

| Corner | setting 0 | setting 12 | setting 31 | nearest to 5.2 ns |
| --- | --- | --- | --- | --- |
| fast, 1.32 V, -40 C | 0.4 ns | 3.5 ns | 8.3 ns | 19 |
| typical | 0.6 ns | 5.1 ns | 12.3 ns | 12 |
| slow, 1.08 V, 125 C | 0.9 ns | 8.1 ns | 19.5 ns | 7 |

At power-on the boot ROM tries all settings with test data in both RAM chips and takes the middle of the longest
row that works, for writing and reading separately: 96 trials, 20 ms. After a restart without power loss it keeps the setting.
The setting is not changed while the system runs. If tests on real chips show that it drifts too far when the chip gets
warm, the driver has to repeat the trial.

**Tests after manufacture** (`rtl/g1r1_selftest.sv`, `layout/scan.tcl`), over the JTAG pins, without a working CPU:

- **Memory self test.** All 45 memory blocks are written and read by a small tester inside the chip (March C-, with
  solid and with checkered data), all at the same time, in under a millisecond. The answer is one bit per memory. IHP's blocks have separate test
  inputs for this, so the normal path gets no slower.
- **Scan chains.** 71,679 of the 72,386 flip-flops can be joined into eight long chains: a tester shifts any state in, gives one clock,
  and shifts the result out. Left out are the power-on reset, the test port itself, and the flip-flops on other clocks
  or the falling edge.

How much the scan test finds, counted by `layout/scan_faults.cpp` on the gates after synthesis (every wire and every
branch of a wire, always 0 or always 1; 3,453,004 faults that can show at a flip-flop):

| Patterns | Faults found |
| --- | --- |
| 1,024 random | 67.4 % |
| 1,024 random, 3,072 aimed at faults still missing | 81.9 % |
| 1,024 random, 16,384 aimed (3.4 s per chip at 48 MHz) | 89.1 % |

More aimed patterns find more: on the gates before the last changes, 41,736 of them (8.4 s) reached 93.7 %, and that is as far as
this program gets: it had tried each missing fault three times.

Factories usually ask for 95 % or more. Some of the missing faults probably cannot be found by any pattern, because the logic
around them never lets them show: of the CPU's fetch protection check, for example, almost nothing was found. How many
there are is not known. Another
60,052 faults lead only to memories, pins or the test port and are not counted. The test does not find wires that are only
too slow.

`layout/scan.sh` tries both tests on the simulated gates, with a tester that uses only the chip's pins:
the memory test calls all 41 blocks good, and with one dead bit put into one block it names that block and no other;
of 12 scan patterns (random and aimed ones) all 858,916 known answer bits are right.

With the chains in, the chip still does its normal work: `layout/gatesim.sh` on these gates checks the signature, starts the
self test and passes all three parts, with the same clock counts as the design where the test prints them.

In the next layout the chains follow the positions of the flip-flops: `layout/run.sh place` once, `layout/or.sh places.tcl 3_place OUT=...`, delete
`1_synth.odb`, and run again with `PLACES=` that file. The timing tools measure the RAM bus with one setting of its delays (`layout/ram_delay.sdc`).
The scan flip-flops add about 1.1 mm² of cells and a little delay.

**The first AI engine's weights in a memory block** (`../rtl/npu/g1_npu.v`). They were 8,192 flip-flops, 0.7 mm² of cells and 6 % of
all wires. With the test circuits in, the cells filled the free space to 63 % (50 % before), and the wires beside the caches no longer fitted.
Now they are in one of IHP's blocks, with the same timing for the software. A read of the weights while the engine runs waits until it is done.

**Secure boot**: [secure-boot.md](secure-boot.md). The owner's key is not part of the logic: it goes into the finished layout
as two contacts per bit (`layout/keybit.py`, `layout/key.py`), so the layout can be made and checked before the key exists.

## Before a factory could make it

| Step | State |
| --- | --- |
| Fine wiring, design rules, layout against netlist | done: 0 violations of the main rules, 0 differences |
| Pad ring with the real pads and pin order | laid out, 0 violations of the minimum rules |
| 1.8 V use of the pads, cells offered in SG13CMOS | to be confirmed by IHP, see [package.md](package.md) |
| Adjustable delay for the RAM bus | in the design since the finished layout, needs a new layout; see "What changed since this layout" |
| Power-on reset | the same |
| Scan chains and memory self test | the same |
| Secure boot: the boot ROM only starts software signed by us | the same; see [secure-boot.md](secure-boot.md) |
| The real signing key, made and kept by the owner of the chip | at the very end: its public half goes into the finished layout in a few minutes |
| Clock | an outside 48 MHz oscillator on the board, no PLL |
| Serial display port with commands from software, scanner port, parallel display in 16-bit colour | in the design since the finished layout; 18 more pads, which fit without a larger chip |
| 48 MHz in the slow case | 48.2 MHz: reached, with almost no room to spare |
| Simulation of the finished gates | done without delays |

## How to run it

```
make SRC=/work test-ihp          # hardware checks with IHP's memory models
layout/run.sh synth; layout/gatesim.sh   # self test on the finished gates, about 1.5 hours
layout/scan.sh                   # tests after manufacture, on the gates, about 25 minutes
layout/run.sh cts                # synthesis to clock tree, about 2 hours on 4 cores
layout/run.sh route              # wiring; the fine wiring takes many hours
```

After the wiring, each with what it reads and writes explained at its top:

| Step | Program |
| --- | --- |
| Speed and early data with the real wires | `layout/or.sh timing.tcl 6_final CORNER=slow SPEF=...` |
| Lists of what to change | `layout/setup.tcl`, `layout/stronger.tcl` (too slow), `layout/early.py` (too early) |
| Change it and redraw only those wires, antenna diodes | `layout/eco.tcl`, 2 to 4 hours |
| The same for a few wires close together | `layout/eco.tcl` with `STOP=1`, then `layout/window.tcl`, 10 minutes |
| The last antenna pins, without changing a wire | `layout/diode.tcl` |
| Same as the original design? After every step that changes cells | `layout/netlist.tcl`, then `layout/same.py`, 1 minute |
| Seal ring, then metal fill | `layout/seal.sh`, `layout/fill.py` |
| Layout against design | `layout/or.sh placed.tcl`, then `layout/lvs.py`, 20 minutes |
| IHP's main design rules, in 64 tiles | `layout/drc_tiles.py` |
| Voltage drop | `layout/or.sh ir.tcl 6_final OUT=... ACTIVITY=... NAMES=...`, 25 minutes, 15 GB |

`layout/config.mk` holds the settings, `layout/chip.mk` the pads and the size, `layout/chip.sdc` the clocks,
`layout/or.sh timing.tcl 4_cts CORNER=slow` measures the speed in one corner, `layout/netlist.tcl` with
`layout/transistors.py` and `layout/same.py` count and compare.
The boot ROM's contents go in as logic (`layout/rtl.py`), the
CPU's register files are flip-flops, the caches are IHP SRAM (`layout/ihp130_sram.sv`).
