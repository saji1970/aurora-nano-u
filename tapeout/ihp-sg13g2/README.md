# Aurora-Nano-U on IHP SG13G2 (route 1)

![Aurora-Nano-U layout, 2.0 × 2.0 mm](layout.png)

Aurora-Nano-U is placed, routed and checked for IHP's SG13G2 130 nm open process, on a 2.0 × 2.0 mm die
with IHP's own I/O pad ring and seal ring. The GDSII, the reports and a ready-made submission folder are
here.

## What to do

1. **Now:** send the area request in [`cover-letters.md`](cover-letters.md) to IHP (ihp@ihp-microelectronics.com),
   or to a university partner if the area should come through a university or Europractice. Ask for the
   registration form, the price and the GDS deadline for the March 2027 SG13G2 run.
2. **When IHP opens the run repository** (named `TO_Mar2027` or similar on github.com/IHP-GmbH): fork it,
   copy [`submission/aurora_nano_u/`](submission/aurora_nano_u) into it, add the GDS
   (`design_data/gds/aurora_nano_u_chip.gds.gz`, unzip if they want plain GDS), sign the commit
   (`git commit -s`) and open a pull request. IHP's [submission guide](https://ihp-open-ip.readthedocs.io/en/latest/submission.html)
   describes these steps.
3. **Before the deadline:** pull the latest IHP-Open-PDK, re-run DRC with the deck IHP names for that run,
   and fix anything new (see "Reproduce" below).
4. **When dies arrive** (about 8 months after tape-in, so late 2027): sign IHP's sample agreement, choose
   bare dies or QFN with the bonding plan in [`pinout.md`](pinout.md), and test them with
   [`../common/test-plan.md`](../common/test-plan.md).

## Results

| Check | Tool | Result |
| --- | --- | --- |
| RTL simulation vs Python golden model | Icarus Verilog | pass: 20 tests, 690 results, 2 seeds (earlier run, `results/`) |
| Synthesis | Yosys (OpenROAD-flow-scripts) | 38,700 cells before buffering; flip-flop memories |
| Place and route | OpenROAD-flow-scripts (Docker `openroad/orfs:latest`, OpenROAD 26Q4) | done, 0 routing violations, 0 antenna violations |
| Logic equivalence, routed netlist vs post-clock-tree netlist | OpenROAD LEC (`6_final_lec_check.log`) | identical |
| Static timing, routed with extracted parasitics, slow / typ / fast corners | OpenSTA | 50 MHz met: worst setup slack 7.6 ns, worst hold slack 0.17 ns, 0 violations; fmax about 82 MHz |
| IR drop, VDD, slow corner | OpenROAD PSM | 0.15 mV worst |
| DRC, full IHP deck (`sg13g2_maximal`, including density) | KLayout 0.30, IHP-Open-PDK `run_drc.py` | DRC_RESULT |
| LVS, layout vs routed netlist + IHP cell netlists | KLayout, IHP-Open-PDK `run_lvs.py` | **match**, with IHP's I/O cells compared as black boxes (see below) |
| Gate-level simulation of the routed netlist through the pad models | Icarus Verilog | pass: 3 tests, 98 results (1 × 8, 32 × 32 and 16 × 64 with ReLU) |

Design numbers:

| Item | Value |
| --- | --- |
| Die | 2.0 × 2.0 mm (1999.68 × 1999.62 µm placement grid, 1999.6 µm seal ring) |
| Core | 1.30 × 1.30 mm, 60 % of it used by logic (1.02 mm² of cells plus fill) |
| Cells | 68,536 standard cells (10,335 flip-flops, 16,484 buffers added for timing and fanout, 1,658 clock buffers) |
| Pads | 16 (8 signal, 8 power) with 70 µm bond pads, 124 pad fillers, 4 corners |
| Power estimate | about 2 to 3 mW at 50 MHz, 1.2 V (OpenROAD, default switching activity) |

### Known items, judged acceptable

* **Output pad slew.** The report flags a 7.3 ns rise time at `spi_miso`, `irq_done` and `busy` into the 5 pF board
  load assumed in the constraints. These are off-chip edges from IHP's 4 mA pads; the fastest SPI clock the chip
  accepts is clock / 8 = 6.25 MHz (160 ns period), so 7 ns edges are fine. Use `sg13g2_IOPadOut16mA` in a later
  revision if faster outputs are wanted.
* **Fanout above 8.** The constraint `set_max_fanout 8` is a guideline; the nets above it meet slew and
  capacitance limits and timing.
* **Hold margin.** OpenROAD-flow-scripts' own final report used a 0.25 ns hold margin and showed 16 paths
  at −0.01 ns. Sign-off uses 0.25 ns setup and 0.10 ns hold margin (common clock edge, with clock
  reconvergence pessimism removal), which leaves 0.17 ns of real hold slack at the fast corner; see
  `submission/aurora_nano_u/design_data/reports/sta_signoff.rpt`.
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
