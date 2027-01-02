# The next Aurora chip: a trial with Chipyard

**The next chip starts in [`eye/`](eye/README.md):** a camera and an AI engine behind one wall, working in simulation, with a proof that raw pictures cannot get out.

**As a small chip of its own in [`eyechip/`](eyechip/README.md)** (January 2027): camera pins in, processor pins out, beside a bought processor.

A trial of [Chipyard](https://github.com/ucb-bar/chipyard) 1.14.0 (June 2026) and its BOOM
processor as the base of a stronger Aurora chip, against our present core: CVA6 as it is in
`g1/rev1`. Nothing here changes rev 1 or NPU2. All figures are from simulation, 26 December 2026.

## Results

Clocks for the same compiled jobs (GCC 13.2, -O3, RV64GC). "Slow RAM" is like the RAM of rev 1.

| Job | Rev 1 (CVA6), its real RAM model | Medium BOOM, slow RAM | Mega BOOM, slow RAM |
| --- | --- | --- | --- |
| CoreMark per MHz (4 rounds, all checks right) | 2.26 | 4.34 (1.9x) | 5.96 (2.6x) |
| Shrink a camera picture to 96 x 96 | 1,197,697 | 490,455 (2.4x) | 242,491 (4.9x) |
| Part of the person detector on the CPU (layers 7 to 12) | 10,948,445 | 6,103,346 (1.8x) | 3,490,295 (3.1x) |
| Logic area in IHP 130 nm, without memories | 4.8 mm2 | 11.7 mm2 (2.5x) | 29.2 mm2 (6.1x) |

CoreMark was run for 4 rounds, too short for an official score. The BOOM chips have a 512 KB second
cache that rev 1 does not have, so part of the lead in the picture job may come from it. The area is
Yosys synthesis of one core with its caches' control logic, before layout, with no speed target. The
clock speed that BOOM would reach in 130 nm was not measured.

**Four medium BOOM cores plus Gemmini** (Berkeley's AI engine, 256 INT8 multipliers), one chip:

| Check | Slow RAM | LPDDR-like RAM |
| --- | --- | --- |
| The same picture job on all four cores at once, against one core | same time, so 4x the work | same time, so 4x the work |
| All four cores reading 128 KB each from RAM, against one core | 3.6x longer: almost no gain | 1.05x longer: almost 4x the work |
| Person detector on Gemmini | 1,419,519 clocks | not run |

Our own NPU2 needs 320,441 clocks for the same network with 64 multipliers and rev 1's real RAM
model: Gemmini takes 4.4 times as many clocks. 77 % of Gemmini's time goes to the depthwise layers,
which its array is not made for. Networks built mainly from ordinary convolutions or matrix products
would suit it better; that was not tested.

## What it means

* BOOM is a real step up for each clock, but the large one costs six times the logic of our core.
  The medium one gives the better return for its size.
* In rev 1 a medium BOOM would make the chip about 51 instead of 32 mm2: see [rev1-boom](rev1-boom/README.md). Four cores with
  a 512 KB cache need about 66 mm2 of cells before the AI engine and first-level caches: too big for 130 nm.
* More cores pay only with faster RAM. The next chip needs an LPDDR-class memory first.
* Keep NPU2 and attach it to a Chipyard chip, instead of using Gemmini. This works, see below.
* BOOM 3 runs RV64GC. It lacks the vector and other extensions of the RVA23 profile, so standard Linux software for
  RV64GC runs, software built for RVA23 does not.

## Linux on BOOM with our NPU2

One medium BOOM with NPU2 attached, in one Chipyard chip (`AuroraBoomNpu2Config`), with the LPDDR-like RAM model.
`g1_npu2.sv` and `g1_npu2_sram.sv` are used unchanged; `AuroraNpu2.scala` connects them.

Linux 6.12 starts, runs our programs and switches the chip off (`results/run-BoomNpu2-linux.txt`, 119.7 million clocks
in all, about 35 minutes of simulation).

| Check | Result |
| --- | --- |
| NPU2 without Linux, 2 photos | scores identical to TensorFlow Lite, 309,406 and 303,021 clocks |
| Unchanged Linux driver, `npu2-check` | all 13 checks right, wrong command lists are refused |
| Person detector from Linux, 4 photos | scores identical to TensorFlow Lite, 306,306 to 313,508 clocks |
| Processor awake during one engine run, driver included | 70,735 to 114,975 clocks; it sleeps for the rest |

"Identical" is about the arithmetic. The network itself is right on 3 of these 4 photos; it misses the person in one.
Shrinking a picture took about 1.0 million clocks here (-O2, under Linux), against 0.49 million in the table above (-O3, no Linux).

The first run was stopped by a debugging check inside BOOM's data cache ("failed too many SCs in a row"). It is a false
alarm: Linux clears the load reservation at each return from a trap with a store that is meant to fail, and 100 traps
at the same stack depth, for example page faults while a file is read, set the check off. With the check turned into a
message, it was printed once and the run went on to a correct end; in a real lock-up it would have been printed again
and again. That the address belongs to a kernel stack is concluded from this, not looked up.

What was changed for this trial system, compared with Aurora OS: no storage, display, camera or modem. The four
photos lie in the start image in the format of our camera. There is no Aurora OS shell, only `linux/sw/init.c`.

How to run:

1. Copy `AuroraNpu2.scala` to `generators/chipyard/src/main/scala/example/`, `AuroraConfigs.scala` to `config/` beside it, and the
   two NPU2 `.sv` files to `generators/chipyard/src/main/resources/vsrc/`. Then `simq.sh AuroraBoomNpu2`.
2. `g1/npu2/chip/tree.sh`, then `g1/npu2/chip/tools/make_net.py DATA --photos PHOTOS 4` for the network and the photos
   (COCO photos, not stored here; `linux/expect.txt` names them and has TensorFlow Lite's scores).
3. `linux/build.sh` with Linux 6.12 and OpenSBI 1.6 sources in `SRC`, then `run.sh BoomNpu2 .../boom.elf linux 100 8 1`.
   `linux/sw/bare.c` is the check without Linux; it links with the start-up files in `bench/`.

`boom-sc-check.patch` (for `generators/boom`) makes one debugging check of BOOM report instead of stop: see above.

Traps: the serial receiver of Chipyard's test bench needs 16 of its own clocks per bit, so the test bench runs at
500 MHz here, otherwise nothing is printed. Linux's own speed test of unaligned access waits for several timer ticks of
5 million clocks each; `lx.config` switches it off.

## How it was measured

* `AuroraConfigs.scala`: the chips. Copy to `generators/chipyard/src/main/scala/config/`. Same surroundings for
  every core. The Medium and Mega models have 16 KB and 32 KB of data cache; rev 1 has 32 KB.
* `slow-memory.patch` (for `generators/testchipip`) adds a RAM model with a delay and a bandwidth limit.
  Slow: 14 clocks, 2 bytes per clock, one access at a time. LPDDR-like: 100 clocks, 8 bytes per clock, overlapping.
  Both are simple models, not a real memory controller.
* `bench/`: the jobs. The same object files run on every chip; only start-up and printing differ. `nnkern2.inc` is the
  code of `g1/npu2/sw/cpu_baseline.c`; its data (`net.h`) comes from `g1/npu2/tools/cpu_baseline.py`.
  Then `mknn > nnin.h`, `mknn8 >> nnin.h`, `mkgem > gw.h`, `build.sh`.
* Gemmini's results (checksums of the last nine layers) equal those of its reference simulator, Spike. It ran with one
  scale per layer, not one per channel as TensorFlow Lite does, so its person / no person answer is not valid;
  the time does not depend on that.
* `synth.sh`: area, in the `openroad/orfs` image. `run.sh`, `simq.sh`: simulation. `results/`: raw output.
* The slow-RAM reading and copying jobs of Mega BOOM were not finished.

Set-up notes: everything ran without a licence, in `/work`. sbt needs Google's Maven Central mirror where
repo.scala-sbt.org is blocked (then `sbt-antlr4` 0.8.3 instead of 0.8.2). Release 1.14.0 points to a deleted
repository (`ibm/rocc-software`); `bench/gem/rocc-software` replaces the one header that is needed. Chipyard's default
simulator ran at about 1,000 to 1,500 clocks per second here; clang and no bus checkers (`simq.sh`) made it faster.

## Not done

Speed in any process, power, layout, Linux on more than one BOOM core, the full Aurora OS on BOOM.
