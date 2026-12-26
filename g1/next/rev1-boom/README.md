# BOOM instead of CVA6 in the first chip: a study

What G1 rev 1 (with NPU2 inside) would be with a medium BOOM processor in place of CVA6: speed, size and
cost in IHP 130 nm. 26 December 2026. A study only: `g1/rev1` keeps CVA6. Figures come from simulation and a
trial layout, not from a made chip.

| | CVA6 (today) | Medium BOOM |
| --- | --- | --- |
| Work per clock, three jobs | 1 | 1.8 to 2.1 |
| Clock, worst case (slow chip, 125 C) | 47.5 MHz | 48.4 MHz |
| Clock, typical chip | 72.7 MHz | 74.3 MHz |
| Processor: logic + memory blocks, after synthesis | 5.66 + 2.65 mm2 | 13.43 + 5.23 mm2 |
| Flip-flops of the processor | 33,551 | 106,980 |
| Whole chip: logic + memory blocks, after synthesis | 15.5 mm2 | 25.8 mm2 |
| Die with pads | 32.3 mm2 (5.7 x 5.7 mm) | about 51 mm2 (7.1 x 7.1 mm) |
| 20 bare chips in SG13CMOS at EUR 1,500 per mm2 | about EUR 48,000 | about EUR 76,000 |
| the same at EUR 1,000 per mm2 | about EUR 32,000 | about EUR 51,000 |
| 20 bare chips in SG13G2 at about EUR 2,800 per mm2 | about EUR 90,000 | about EUR 142,000 |

## Speed with rev 1's slow RAM

Clocks for the same compiled jobs. BOOM has no second cache here, like rev 1.

| Job | CVA6 in rev 1 | Medium BOOM | Small BOOM |
| --- | --- | --- | --- |
| CoreMark, 4 rounds | 1,769,966 | 923,465 (1.9x) | 1,467,847 (1.2x) |
| Shrink a camera picture to 96 x 96 | 1,197,697 | 559,722 (2.1x) | 949,933 (1.3x) |
| Part of the person detector on the CPU | 10,948,445 | 6,155,415 (1.8x) | 9,880,391 (1.1x) |
| Read 512 KB in order | 944,718 | 401,886 (2.4x) | 522,971 (1.8x) |
| Copy 256 KB | 795,078 | 593,665 (1.3x) | 633,900 (1.3x) |
| 3,000 reads all over the RAM | 105,291 | 190,262 (0.55x, slower) | 190,450 (0.55x) |

* Without the 512 KB second cache of the first trial (`../README.md`) BOOM loses at most 14 % in the first three jobs.
* 32 KB of data cache instead of 16 KB, or a second cache of 64 KB, brings nothing in the first three jobs.
* Reads all over the RAM get slower: BOOM always fetches 64 bytes, CVA6 in rev 1 only 16.
* The AI engine works by itself, so the person detector on NPU2 (142 ms per picture) does not get faster.

## Size and clock

`layout/` turns the BOOM core with its first caches into gates and lays it out up to the clock wires, with the
settings of `g1/rev1/layout/config.mk`. The memories are IHP's ready-made blocks (59 of them; CVA6 has 24).

* BOOM carries registers that only serve debugging in simulation. `boom-no-debug-state.patch` removes them: 0.9 mm2 less
  logic, and all jobs take exactly as many clocks as before.
* After the clock wires BOOM's logic takes 9.8 mm2 (synthesis adds many buffers that placement removes).
* The die is an estimate: rev 1's core area of 24.5 mm2 scaled with the area after synthesis, plus the same pad ring. Packed more
  tightly it could be about 45 mm2. It would still fit the 13 x 13 mm package.

## What the figures rest on

* CVA6's clock is that of the whole chip before NPU2, BOOM's is that of the core alone. With NPU2 the whole
  chip came out at 46.5 MHz (worst case) and 70.5 MHz (typical) later the same day, 62 % full; the comparison stays the same. The rest of the chip
  could make it slower. Wire lengths are estimated from the placement; no fine wiring, design rules or heat.
* The RAM of rev 1 is simulated with its real controller, BOOM's with a simple model (14 clocks of delay, then 2 bytes per
  clock). The camera and the AI engine did not compete with BOOM for the RAM.
* The two-port memory blocks: what they return when a word is read and written in the same clock was not checked.
* Power was not measured. BOOM has three times as many flip-flops as CVA6, so expect more.
* Prices: IHP's page for open-source designs. EUR 1,000 applies if all customers together order more than 150 mm2.

## What it would take

BOOM speaks TileLink, rev 1's blocks use another bus: a bridge with the interrupts, the timer and the debug
port has to be written, and every self test, Aurora OS and the layout done again. Linux with NPU2 on BOOM already runs
in simulation (`../README.md`).

## How to run it

1. `AuroraConfigs.scala` as in `../README.md`; apply `boom-no-debug-state.patch` in `generators/boom`.
2. `simq.sh AuroraBoomNoL2 AuroraBoomNoL2D32 AuroraBoomL2x64 AuroraSmallBoomNoL2`, then `run.sh BoomNoL2 cy1.elf slow 14 2 0` and so on.
3. `layout/run.sh cts` (about 45 minutes on 4 cores), then `layout/or.sh timing.tcl 4_cts CORNER=slow`.
