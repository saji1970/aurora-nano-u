---
name: new-chip
description: Design a chip for this project: pick the processor, AI engine and tools (ChipKit, ORFS, Chipyard/BOOM, CVA6), follow the Aurora chip architecture, write spec, model, RTL and tests, and run it to an IHP tape-out package.
---

# New chip: tools, architecture and the design loop

Use this when the person describes a chip in words ("an SPI-controlled 4-channel PWM
controller", "a stronger glasses chip", "add an AI engine") and wants it designed,
verified and laid out. Read section 1 first: it decides which tools and which
architecture the rest of the work uses.

## 1. What kind of chip is it?

| Kind | Example in this repo | Flow |
| --- | --- | --- |
| Small block with no processor: a peripheral or accelerator driven over SPI | `chips/pwm4`, `chips/aurora_nano_u` (IHP__TPU4572) | ChipKit (sections 4 to 9) |
| Linux computer chip for the glasses, now | Aurora G1 rev 1: CVA6 + our blocks + NPU2, `g1/rev1` | section 2, layout with `g1/rev1/layout` |
| Stronger next chip | trial in `g1/next` (branch `claude/project-thread-q84pju`): Chipyard + medium BOOM + NPU2 | section 2 + section 3 Chipyard notes |
| The 6 nm product chip | `docs/aurora-g1-soc-spec.md` | spec only; needs a design partner and licensed PHYs |

## 2. Processor and AI engine choices (measured in this project, Dec 2026)

| Option | Use it when | Facts we measured or checked |
| --- | --- | --- |
| No processor | a fixed job a host microcontroller can steer | pwm4: 0.016 mm2 logic, 13 min from spec to sign-off |
| Own RV32IMA "R1" (`g1/rtl`, rev 0) | teaching, tiny no-MMU Linux in simulation | boots Linux 6.8 no-MMU in Verilator; not made in silicon |
| **CVA6** RV64GC, Sv39 MMU (OpenHW, Solderpad 2.0) | **the first chip (rev 1)**: standard Linux, plain SystemVerilog, small | 4.8 mm2 logic in IHP 130 nm; CoreMark/MHz 2.26; ETH's Basilisk (CVA6 Linux SoC) was made at IHP 130 nm, 34 mm2, 62 MHz; in rev 1 it writes through to RAM, about 16 clocks per store |
| **BOOM** medium (out-of-order, Chisel, inside Chipyard) | **the next chip**, with LPDDR-class RAM, in 16/22 nm | 1.8-2.4x CVA6 per clock for 2.5x logic (11.7 mm2 at 130 nm); CoreMark/MHz 4.34; still maintained (31 commits in 12 months to Nov 2026) |
| BOOM mega | only if area is cheap | 2.6-4.9x per clock for 6.1x logic (29.2 mm2 at 130 nm); CoreMark/MHz 5.96 |
| Several cores | only with faster RAM | 4 medium BOOMs: 4x the work from cache, almost no gain on rev 1's 100 MB/s RAM, almost 4x with LPDDR-like RAM |
| **NPU2** (ours, `g1/npu2`) | the AI engine for every Linux chip | 64 INT8 multipliers, 64 KB picture memory, bit-exact with TensorFlow Lite; person detector 142 ms at 320x240; ~3.3 mm2 at 130 nm; works unchanged behind CVA6 and behind BOOM in Chipyard |
| Aurora-Nano engine | the small IHP test chip only | 8 MACs, 1 KB weights |
| Gemmini (Chipyard) | matrix-heavy networks, not depthwise ones | 4.4x more clocks than NPU2 on our person detector (77 % in depthwise layers) |
| GPU | not wanted | Saji decided 2026-12-26: AI engine, no GPU. A small overlay block later at most |

Rules of thumb:
- **RAM decides speed.** Rev 1's two HyperBus RAM chips give about 96-100 MB/s for the whole
  chip; 32x more NPU multipliers gave only 1.4x. Before adding cores or multipliers, raise
  memory bandwidth (LPDDR4X needs 16/22 nm and a licensed PHY).
- BOOM 3 and CVA6 run RV64GC; neither has the RVA23 vector extensions, so software built
  for RVA23 will not run.
- Keep the 5G modem, Wi-Fi/BT, GNSS, PMIC and audio codec as separate chips.
- Saji's standing choices: open-source RISC-V base we control, Linux with our own drivers and
  user space (no Android), no Chinese suppliers, free tools, nothing ordered without his word.

## 3. The Aurora chip architecture (copy this shape for any Linux chip)

`g1/rev1/docs/architecture.md` is the reference; read it, and the rev 1 thread's branch for the
newest state. The shape:
- **CPU** with AXI4 64-bit, through our AXI bridge (bursts, atomics, LR/SC) to a **memory
  arbiter** that also serves the DMA masters: camera capture, projector port, image block
  (shrink, JPEG), USB host, eMMC host.
- **Device bus**, 32-bit: boot ROM, CLINT, PLIC, two 16550 UARTs (console, modem), SPI for SD,
  audio (I2S, PDM), GPIO/system control, NPU, eMMC, USB (OHCI). Use register maps Linux already
  knows (16550, PLIC, CLINT, SiFive SPI, OHCI) so stock drivers work; our own blocks document
  their registers at the top of their RTL file.
- **Memory map** (keep it for new chips): boot ROM 0x0001_0000, CLINT 0x0200_0000, PLIC
  0x0C00_0000, peripherals 0x1000_0000+, NPU 0x4000_0000, media blocks 0x4300_0000+, DRAM
  0x8000_0000 cached and again at 0xC000_0000 uncached for DMA buffers.
- **Boot**: boot ROM reads a table from eMMC sector 1, shows the start-up picture, loads
  OpenSBI + Linux 6.12 + device tree; SD card as fallback and for installs.
- **One clock** (48 MHz in rev 1) and one reset; every pin with logic is listed in
  `g1/rev1/docs/pins.csv` (change it only with `tools/pinmap.py` / `make pins`, and tell the
  board thread).
- Every block gets: RTL, a Linux driver, a test in the simulation (`make ...-test`), and a line in
  the architecture doc.

## 4. Tools (all free)

| Tool | For | Notes |
| --- | --- | --- |
| ChipKit (`chipkit/`) | small digital chips with the IHP pad ring, start to package | `python3 chipkit/chipkit.py new/plan/run`; Docker image `chipkit/docker`; free GitHub Actions runs (`.github/workflows/chipkit.yml`) |
| OpenROAD-flow-scripts (`openroad/orfs` image) | layout of large chips with SRAM macros (rev 1) | `g1/rev1/layout/run.sh`; place SRAM blocks by hand, lanes ~90 um; `DONT_USE sg13g2_IOPad*`; INFER_CLKGATES=1 cut power 65 % |
| Yosys | synthesis, area estimates | `synth -noabc` first for multiplier-heavy RTL or ABC hangs; no `hilomap -singleton` |
| KLayout >= 0.30.5 | fill, DRC, LVS, seal ring, pictures | Ubuntu has 0.30.0; ChipKit's image takes 0.30.14 from nixpkgs |
| Icarus Verilog + cocotb | block tests against a Python model | fast, used by ChipKit |
| Verilator (+ clang) | whole-SoC simulation, Linux boots | ~50 k clocks/s for rev 1; built `-march=native`, rebuild after a container restart |
| Chipyard 1.14 (Chisel, sbt) | BOOM, Rocket, Gemmini, SoC generation | conda env from the lean lock file with micromamba; sbt through Google's Maven Central mirror; clang + `WithoutTLMonitors` or simulation crawls at 1-1.5 kHz; test bench at 500 MHz or the UART prints nothing; `boom-sc-check.patch` for Linux; attach our SystemVerilog blocks as BlackBoxes (`g1/next/AuroraNpu2.scala`) |
| Spike, QEMU | reference ISA model; Aurora OS demo on a Mac | |
| OpenSBI 1.6, Linux 6.12, BusyBox | software stack | publish GPL changes |
| TensorFlow Lite (ai-edge-litert) | reference for NPU results | it rounds twice in convolutions, once in fully connected layers |

Container traps: start `dockerd` by hand; run long jobs with `setsid nohup`; several hosts are
blocked (klayout.org, repo.scala-sbt.org, huggingface), so use the mirrors noted above.

## 5. Where to make it and what it costs

| Route | Cost | Fit |
| --- | --- | --- |
| SMACD 2027 Open-Source Design Challenge (IHP SG13G2) | free | <= 5 mm2 with the IHP pad frame; paper + public repo by 19 Feb 2027; chips go to a university lab |
| Tiny Tapeout (TTIHP27a, IHP) | EUR 80 per tile (~0.03 mm2) | tiny blocks; closes 8 Mar 2027 |
| IHP SG13CMOS / SG13G2 MPW | EUR ~1,500 / ~2,800 per mm2, 20 dies, 6-8 months | rev 1 at 32 mm2: about EUR 32-48k |
| 16/22 nm, 6 nm | design partner + licensed PHYs | next chip / product chip |

## 6. Write the spec (decide, don't ask, unless it changes the goal)
Write `chips/<name>/SPEC.md` (or the chip's docs folder), short:
- What it does in 3-5 sentences, host interface (SPI mode 0 by default for small chips).
- Every pin: name, direction, width, synchronous or asynchronous.
- Registers / commands with addresses, bit fields, reset values.
- Clock (50 MHz default on SG13G2) and anything with a rate.
- Pad budget: each pin bit is one pad; each side also has one power pair, so a side holds
  (die_um - 641) / 80 - 2 signal pads: 2 on a 1.0 mm die, 8 on 1.5 mm, 14 on 2.0 mm
  (`chipkit plan` checks; `die_mm: auto` picks the smallest die that fits).
Say which defaults you picked.

## 7. Reference model, then RTL, then tests
- `tests/model.py`: a plain Python model of the chip, obviously correct, not fast.
- RTL (Verilog-2005 or SystemVerilog, synthesisable): one clock, active-low `rst_n`
  synchronised inside; every asynchronous input through a 2-flop synchroniser and marked
  `async: true`; SPI oversampled in the system clock (clk >= 8 x SCK, see `rtl/an_spi_slave.v`),
  never clocked from SCK; no latches, no `#` delays, `default_nettype none`; outputs from flops.
- `tests/test_<name>.py` (cocotb): reset, directed tests per register, a seeded random test
  of a few hundred transactions against the model. Run
  `python3 chipkit/chipkit.py run chips/<name>/chip.yaml check sim` until all pass; change
  the model only if it is the one that disagrees with SPEC.md. Plant one bug, confirm a test
  fails, revert.

## 8. Layout and sign-off with ChipKit
    python3 chipkit/chipkit.py new chips/<name>          # template
    python3 chipkit/chipkit.py run chips/<name>/chip.yaml generate-
`synth` stops early if the logic won't fit and names a die size (Aurora-Nano-U routes at 80 %
of the core by ORFS synthesis area). `sta` fails: lower `clock.mhz` or add a pipeline stage.
Routing violations: lower `flow.place_density`. A new DRC rule failing: fix it in
`chipkit/flow/ihp-sg13g2` so every chip gets the fix. Long runs: push and let the GitHub
workflow run them for free.

## 9. Report back
Dashboard: `build/report/index.html`. Tell the person what the chip does, pins, die size,
tests, timing (fmax), DRC/LVS, and where the IHP package zip is. Commit the chip folder, not
`build/`. For a Linux chip, also say which processor and AI engine you chose and why, with the
numbers from section 2.
