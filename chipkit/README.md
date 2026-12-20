# ChipKit: describe a chip in one file, get a tape-out package

ChipKit turns a short `chip.yaml` plus your Verilog into a signed-off IHP SG13G2
(130 nm) layout and an IHP Open-Silicon submission package, with one command and
only free, open-source tools. It packs what we learned by hand on Aurora-Nano-U
(IHP__TPU4572) so the next chip doesn't have to learn it again.

```
python3 chipkit/chipkit.py new chips/mychip        # template: chip.yaml, counter RTL, cocotb test
python3 chipkit/chipkit.py plan chips/mychip/chip.yaml   # die, core, pad ring (instant)
python3 chipkit/chipkit.py run chips/mychip/chip.yaml    # every stage, check to package
```

Open `chips/mychip/build/report/index.html` for the dashboard: each step with pass or fail,
time and log, the area, timing, DRC and LVS results, the pad ring and a picture of the layout.
It refreshes itself while a run is going.

## What it does for you

| Stage | What happens | What used to be manual |
| --- | --- | --- |
| check | spec checks, pad-ring fit, RTL lint, chip top lint with IHP pad models | |
| sim | cocotb tests against a Python reference model (or any command) | |
| generate | chip top with every pad, ORFS config, timing constraints, power grid, seal ring | hand-written `aurora_nano_u_chip.v`, `config.mk`, `constraint.sdc`, seal ring |
| synth | Yosys; stops in seconds if the logic won't fit, and says which die size will | found out after a 1.5 h layout run |
| layout | OpenROAD floorplan, placement, clock tree, routing; layout picture | |
| fill | IHP filler, then tight Metal1-5 fill, then GatPoly fill snapped to 5 nm | three density fixes found by trial and error |
| sta | sign-off timing, 3 corners, routed parasitics, fmax | |
| lvs | IHP deck, pad cells as black boxes (their labels don't match IHP's own CDL) | a patched deck by hand |
| drc | density rules first (minutes), then the full IHP deck; recommended rules reported separately | 80 min to find a density failure |
| package | IHP__XXX1234 repo layout: GDS with the IP name as top cell, netlists, info.json, README, zip | |

The power grid includes the Metal2/Metal3 straps and the placement blockages under them
that IHP's density rules need; `flow/ihp-sg13g2/` holds every one of those scripts.

## chip.yaml

```yaml
name: pwm4                    # lower case; names files and the top cell
description: SPI-controlled 4-channel PWM controller
top: pwm4                     # your core module
process: ihp-sg13g2
die_mm: auto                  # or [1.5, 1.5]; auto = smallest die whose pad ring holds the pins
clock: {port: clk, mhz: 50}
rtl: [rtl/pwm4.v]
pins:                         # every core port becomes a pad (width: N makes N pads)
  clk:      {dir: in}
  rst_n:    {dir: in, async: true}   # async = synchronised in the core, not timed
  spi_miso: {dir: out}               # drive_ma: 4 (default), 16 or 30
  pwm:      {dir: out, width: 4}     # side: north|east|south|west to pin a pad to a side
tests:
  - {kind: cocotb, module: test_pwm4, dir: tests}
  - {kind: command, run: "make sim"}  # any other test
flow:
  place_density: 0.65         # lower it if routing leaves violations
  memory_max_bits: 16384      # memories up to this size become flip-flops
  orfs: {}                    # any other OpenROAD-flow-scripts variable
ihp:
  ip_name: PWM0001            # IHP Open-Silicon name: category letters + 4 digits
  repository: https://github.com/<you>/IHP__PWM0001
```

Each side of the pad ring gets one supply pair in the middle (north/south 1.2 V core,
east/west 3.3 V I/O) and an even share of the signal pads, in `pins` order.

## Where it runs

- **Anywhere with Docker.** ChipKit starts the `chipkit:dev` image itself (and builds it once,
  about 10 minutes, from `docker/Dockerfile`). The image pins OpenROAD-flow-scripts,
  KLayout 0.30.14, Icarus Verilog, cocotb and the IHP-Open-PDK commit used for IHP__TPU4572.
- **Free on GitHub.** `.github/workflows/chipkit.yml` builds every changed chip under `chips/`
  on each push (public repositories get 4-core runners for free, up to 6 hours a job) and
  uploads the dashboard, logs, timing reports and package zip as the run's artifact. You can
  also start it by hand from the Actions tab and pick a chip and stages.
- **Inside the image** (or with every tool installed): set `CHIPKIT_LOCAL=1`.

Run part of the flow by naming stages: `run chip.yaml check sim`, or `run chip.yaml synth-`
for synth and everything after it. `CHIPKIT_DRC=density` skips the full DRC deck for quick
iterations; `CHIPKIT_CORES` limits the cores used.

## From an idea to a chip with Claude Code

`.claude/skills/new-chip/SKILL.md` teaches Claude Code the whole loop: write a short spec
from your sentence, write the Python reference model, the Verilog and the cocotb tests,
iterate until simulation passes, plant a bug to prove the tests catch it, then run the flow
and fix what it reports. `chips/pwm4/` was made that way from one line:
"an SPI-controlled 4-channel PWM controller".

## Examples

| Chip | What | Die |
| --- | --- | --- |
| [chips/pwm4](../chips/pwm4) | SPI 4-channel PWM controller, made from one sentence | 1.25 mm (auto) |
| [chips/aurora_nano_u](../chips/aurora_nano_u) | Aurora-Nano-U / IHP__TPU4572 language-model accelerator, now one chip.yaml | 2.0 mm |

## Limits so far

- IHP SG13G2 only (the flow is written so a second process is a new `flow/<process>/` folder).
- Digital only, one clock domain, no SRAM macros (memories become flip-flops).
- Bidirectional pads are not generated yet: use separate in and out pins.
- No gate-level simulation stage yet (ORFS runs a logic-equivalence check after resizing).
