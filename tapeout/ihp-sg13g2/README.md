# Aurora-Nano-U on IHP SG13G2 (route 1)

![Aurora-Nano-U layout, 2.0 × 2.0 mm](layout.png)

Aurora-Nano-U is placed, routed and checked for IHP's SG13G2 130 nm open process, on a 2.0 × 2.0 mm die
with IHP's own I/O pad ring and seal ring. The GDSII, the reports and a ready-made submission folder are
here.

## What to do

IHP's free FMD-QNC shuttles, which used `TO_` repositories and preferred designs under 2 mm², ended with
the September 2025 run. IHP now runs **Open-Silicon MPWs**: each design lives in its own public repository
in a fixed layout and is requested through an issue on
[`IHP-GmbH/Open-Silicon-MPW`](https://github.com/IHP-GmbH/Open-Silicon-MPW). This chip is packaged that
way in [`../ihp-open-silicon/IHP__TPU4572`](../ihp-open-silicon/IHP__TPU4572/README.md).

1. **Free route, by 19 February 2027:** publish `IHP__TPU4572` as a public GitHub repo and enter it in the
   [SMACD 2027 Open-Source Design Challenge](https://smacd-conference.org/downloads/SMACD2027-Open-Source-Design-Challenge-Call-with-silicon.pdf)
   with a 4-page paper. Designs up to 5 mm² on IHP's padframe qualify; the winner is made on IHP's next
   open run at no cost. Paper draft: [`../smacd2027/`](../smacd2027/README.md).
2. **Paid route (future option, not planned now):** register the area on IHP's design-kit portal, sign IHP's Open Silicon MPW participation
   agreement (or register through EUROPRACTICE, open-source SG13G2 deadline 26 March 2027), then open a
   "Request for submission <run> IHP__TPU4572" issue on `IHP-GmbH/Open-Silicon-MPW` with the repo URL and a
   `.gitmodules` entry under `<run>/Digital`. The letter in [`cover-letters.md`](cover-letters.md) still
   works as the first email to IHP.
3. **Before the deadline:** pull the latest IHP-Open-PDK, re-run DRC with the deck IHP names for that run,
   and fix anything new (see "Reproduce" below).
4. **When dies arrive** (about 6 months after tape-in): sign IHP's sample agreement, choose
   bare dies or QFN with the bonding plan in [`pinout.md`](pinout.md), and test them with
   [`../common/test-plan.md`](../common/test-plan.md).

## Results

| Check | Tool | Result |
| --- | --- | --- |
| RTL simulation vs Python golden model | Icarus Verilog | pass: 20 tests, 690 results, 2 seeds (earlier run, `results/`) |
| Synthesis | Yosys (OpenROAD-flow-scripts) | 38,700 cells before buffering; flip-flop memories |
| Place and route | OpenROAD-flow-scripts (Docker `openroad/orfs:latest`, OpenROAD 26Q4) | done, 0 routing violations, 0 antenna violations |
| Metal and active fill | IHP filler macros + `../scripts/tight_metal_fill.drc` + `../scripts/tight_gatpoly_fill.drc` | every layer meets its global and 800 µm window density (table below) |
| Logic equivalence, routed netlist vs post-clock-tree netlist | OpenROAD LEC (`6_final_lec_check.log`) | identical |
| Static timing, routed with extracted parasitics and propagated clocks, slow / typ / fast corners | OpenSTA | 50 MHz met at every corner, 0 violations: worst setup slack 7.06 ns (slow), worst hold slack 0.03 ns (fast) on top of a 0.10 ns hold margin; fmax about 77 MHz |
| IR drop, VDD, slow corner | OpenROAD PSM | 0.36 mV worst |
| DRC, full IHP deck (all 38 rule tables plus `sg13g2_maximal`, density and off-grid included) | KLayout 0.30, IHP-Open-PDK `run_drc.py` | **clean on every required rule**; 814 hits on three recommended-only pad rules (`Pad.fR`, `Pad.kR`, `Pad.d1R`), all at IHP's bond pads (see below) |
| LVS, layout vs routed netlist + IHP cell netlists | KLayout, IHP-Open-PDK `run_lvs.py` | **match**, with IHP's I/O cells compared as black boxes (see below) |
| Gate-level simulation of the routed netlist through the pad models | Icarus Verilog | pass: 3 tests, 98 results (1 × 8, 32 × 32 and 16 × 64 with ReLU) |

Global density after fill (IHP limits in brackets): Activ 39.6 % (35 to 55), GatPoly 15.4 % (≥ 15), Metal1 48.8 %,
Metal2 39.5 %, Metal3 47.8 %, Metal4 47.9 %, Metal5 50.7 % (35 to 60), TopMetal1 49.4 %, TopMetal2 44.6 % (25 to 70).
No 800 µm window falls below 25 %.

Design numbers:

| Item | Value |
| --- | --- |
| Die | 2.0 × 2.0 mm (1999.68 × 1999.62 µm placement grid, 1999.6 µm seal ring) |
| Core | 1.30 × 1.30 mm, 70 % of the placeable area used by cells (1.18 mm²) |
| Cells | 58,424 standard cells (10,335 flip-flops, 6,403 buffers added for timing and fanout, 1,659 clock buffers, 331 antenna diodes) plus 39,350 filler cells |
| Pads | 16 (8 signal, 8 power) with 70 µm bond pads, 124 pad fillers, 4 corners |
| Power estimate | about 3 mW at 50 MHz, 1.2 V (OpenROAD, default switching activity) |
| Power grid | Metal1 rails; Metal2 (4 µm) and Metal3 (2 µm) straps that also carry the Metal2/Metal3 density; TopMetal1/TopMetal2 straps; Metal5/TopMetal1 core ring |

### Known items, judged acceptable

* **Output pad slew.** The report flags a 7.3 ns rise time at `spi_miso`, `irq_done` and `busy` into the 5 pF board
  load assumed in the constraints. These are off-chip edges from IHP's 4 mA pads; the fastest SPI clock the chip
  accepts is clock / 8 = 6.25 MHz (160 ns period), so 7 ns edges are fine. Use `sg13g2_IOPadOut16mA` in a later
  revision if faster outputs are wanted.
* **Fanout above 8.** The constraint `set_max_fanout 8` is a guideline; the nets above it meet slew and
  capacitance limits and timing.
* **Hold margin.** Timing uses 0.25 ns setup and 0.10 ns hold margin (clock uncertainty in
  `constraint.sdc`). The tightest hold path, at the fast corner, still has 0.03 ns beyond that margin,
  so about 0.13 ns of real hold slack; see `submission/aurora_nano_u/design_data/reports/sta_signoff.rpt`.
* **Recommended pad rules (not required).** IHP marks rules ending in `R` as recommendations. Three of
  them fire, all at the 16 bond pads, which are IHP's own `bondpad_70x70` cells sitting on IHP's I/O cells as
  IHP's pad-ring script places them: `Pad.fR` (234, metal leaves a pad over less than the recommended 7 µm),
  `Pad.kR` (576, TopVia2 inside IHP's bond pad cell itself) and `Pad.d1R` (4, active area 11.2 µm from a pad
  corner). Every required rule is clean. The full result is
  `submission/aurora_nano_u/design_data/reports/drc_full.lyrdb` (open it in KLayout over the GDS).
* **Fill.** IHP's filler macros alone left the core short of Metal2-Metal4 density and the die short of
  GatPoly. The power grid therefore has Metal2 and Metal3 straps (with no cells under the Metal2 straps,
  so every cell pin stays reachable), a second pass fills the gaps in the core with 1-4 µm metal squares,
  and a third replaces IHP's Activ fill in the left and right pad-ring bands with GatPoly fill. All fill
  is floating and on IHP's 5 nm grid.
* **LVS of the I/O cells.** Compared transistor by transistor, IHP's own `sg13g2_io` cells do not match
  their library netlist: the GDS labels split supply rails into several pieces and leave the substrate
  unnamed, and the clamp cells extract differently. These are foundry cells that IHP has already
  verified, so LVS treats them as black boxes, the normal handling for hard IP. Every standard cell,
  every net of the core and every connection from the core to the pads is still checked. The change to
  IHP's deck is `../scripts/sg13g2_lvs_blackbox_pads.patch`, and `../scripts/lvs_blackbox_pads.py`
  prepares the schematic. A check that swaps two pins of one gate makes LVS fail, as it should.
* **Flip-flop memories.** The 1 KB of weights are flip-flops rather than an SRAM macro. This takes more area
  but keeps LVS and test simple, and the die is set by the pad ring anyway.

## Files

| Path | Contents |
| --- | --- |
| `submission/aurora_nano_u/README.rst` | design description for IHP's TO_ repository |
| `submission/aurora_nano_u/metadata.json` | IHP's run metadata (design name, size, samples) |
| `submission/aurora_nano_u/LICENSE` | Apache-2.0 |
| `submission/aurora_nano_u/design_data/src/` | RTL and the OpenROAD-flow-scripts configuration |
| `submission/aurora_nano_u/design_data/gds/aurora_nano_u_chip.gds.gz` | final GDSII with seal ring and metal fill |
| `submission/aurora_nano_u/design_data/reports/` | DRC, LVS, timing, power, area and IR-drop reports |
| `submission/aurora_nano_u/design_data/logs/` | flow logs |
| `submission/aurora_nano_u/doc/` | pinout, bonding plan, test plan |
| `pinout.md`, `bonding-plan-qfn24.*`, `bonding-table-qfn24.csv` | pads and QFN-24 bonding |
| `cover-letters.md` | emails to IHP and a university partner |

## Reproduce

Everything ran in a Linux container with open-source tools only:

```
# 1. place and route (about 1.5 hours on 4 cores)
mkdir -p work/designs/ihp-sg13g2 && cp -r submission/aurora_nano_u/design_data/src work/designs/ihp-sg13g2/aurora_nano_u
mkdir -p work/designs/ihp-sg13g2/aurora_nano_u/rtl && mv work/designs/ihp-sg13g2/aurora_nano_u/*.v work/designs/ihp-sg13g2/aurora_nano_u/rtl/
docker run --rm -v $PWD/work/designs/ihp-sg13g2/aurora_nano_u:/OpenROAD-flow-scripts/flow/designs/ihp-sg13g2/aurora_nano_u \
  openroad/orfs:latest bash -c "cd /OpenROAD-flow-scripts && source env.sh && cd flow && \
  make DESIGN_CONFIG=./designs/ihp-sg13g2/aurora_nano_u/config.mk NUM_CORES=4"

# 2. seal ring (already in design_data/src/sealring.gds.gz), from IHP-Open-PDK with submodules
klayout -n sg13g2 -zz -r $PDK/libs.tech/klayout/tech/scripts/sealring.py \
  -rd width=1999.6 -rd length=1999.6 -rd output=sealring.gds.gz

# 3. sign-off: see ../scripts/signoff.sh (DRC, LVS, STA)
```
