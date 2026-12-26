---
name: new-chip
description: Turn a plain-language chip idea into a ChipKit chip (chip.yaml, Verilog, Python reference model, cocotb tests) and run it to a tape-out package on IHP SG13G2.
---

# New chip from a description

Use this when the person describes a chip in words ("an SPI-controlled 4-channel PWM
controller", "a tiny matrix-multiply engine") and wants it designed, verified and laid out.
ChipKit lives in `chipkit/` of the aurora-nano-u repo; read `chipkit/README.md` once.

## 1. Pin down the spec (write it, don't ask unless it changes the goal)
Write `chips/<name>/SPEC.md` first, short:
- What it does, in 3-5 sentences, and the host interface (SPI mode 0 is the default:
  it needs 4 pins and every microcontroller has it).
- Every pin: name, direction, width, synchronous or asynchronous.
- Registers / commands with addresses and bit fields, reset values.
- Clock (50 MHz default on SG13G2) and anything with a rate (PWM frequency, baud...).
- Pad budget: each pin bit is one pad. Each side also carries one power pair, so a
  side holds (die_um - 360) / 80 - 2 signal pads: 6 on a 1.0 mm die, 12 on 1.5 mm,
  18 on 2.0 mm (`chipkit plan` checks). Small logic fits a 1.0 mm die (core ~0.09 mm2).
Pick sensible defaults and say which you picked. Ask only if a choice changes what the chip is for.

## 2. Start from the template
    python3 chipkit/chipkit.py new chips/<name>
Then edit `chip.yaml` (name, description, die_mm, clock, pins, ihp.ip_name) and
`chipkit plan chips/<name>/chip.yaml` to see the pad ring.

## 3. Write the reference model before the Verilog
In `tests/model.py`: a plain Python class that behaves like the chip cycle by cycle
(or transaction by transaction). Keep it obviously correct, not fast. The cocotb tests
drive the same stimulus into the model and the RTL and compare every output.

## 4. Write the RTL (Verilog-2005, synthesisable)
Rules that keep the flow happy:
- One clock (`clock.port`), active-low reset `rst_n` synchronised inside (2 flops).
- Every asynchronous input (SPI pins, buttons, reset) goes through a 2-flop
  synchroniser and is marked `async: true` in chip.yaml (it is then not timed).
- SPI: oversample SCK/CS/MOSI in the system clock domain (clk >= 8 x SCK), as
  `rtl/an_spi_slave.v` does; do not clock logic from SCK.
- No latches, no initial blocks for logic, no `#` delays, `default_nettype none`.
- Memories up to a few KB are fine as flip-flops (`flow.memory_max_bits`).
- Outputs come straight from flops where possible.

## 5. Tests (cocotb)
`tests/test_<name>.py`: reset, then directed tests for each register/command, then a
randomised test (fixed seed, a few hundred transactions) checked against the model.
Add a test that would catch an off-by-one in every counter. Run:
    python3 chipkit/chipkit.py run chips/<name>/chip.yaml check sim
Iterate on RTL (never on the model to match the RTL, unless the model is the one that's
wrong per SPEC.md) until every test passes. Then plant one bug on purpose, confirm a test
fails, and revert it.

## 6. Layout and sign-off
    python3 chipkit/chipkit.py run chips/<name>/chip.yaml generate-
(the trailing `-` means "this stage and every one after"). If `synth` says the logic
does not fit, raise `die_mm` to the size it suggests. If `sta` fails, lower `clock.mhz`
or add a pipeline register. If `layout` leaves routing violations, lower
`flow.place_density` (0.55). Density/DRC/LVS fixes for IHP are already built in;
if a new rule fails, read `build/signoff/drc*/` and fix it in `chipkit/flow/ihp-sg13g2`
so every chip gets the fix.
On a laptop without Docker, or for a long run, push the branch: the
`.github/workflows/chipkit.yml` workflow runs every stage on GitHub for free (public repo)
and uploads the dashboard and the package.

## 7. Report back
The dashboard is `build/report/index.html` (stages, area, timing, DRC/LVS, layout picture).
Tell the person: what the chip does, pins, die size, test count, timing (fmax), DRC/LVS
result, and where the IHP package zip is. Commit `chips/<name>/` but not `build/`.
