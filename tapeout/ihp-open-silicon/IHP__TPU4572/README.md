# IHP__TPU4572: Aurora-Nano-U

Aurora-Nano-U is a small, open-source accelerator for the core operation of language-model inference:
a matrix-vector multiply y = W·x with INT8 or INT4 weights, driven over SPI. It is a complete padded
chip, 2.0 × 2.0 mm with IHP's seal ring, in IHP SG13G2, for the IHP Open-Silicon MPW, category
**Digital / TPU** (machine-learning accelerator).

![Layout](doc/layout.png)

- `doc/`: datasheet, specification, TRL assessment, `info.json`
- `dependencies/`: none (I/O cells, bond pads and standard cells come from the IHP Open PDK)
- `release/v.1.0.0/`: final GDS (`TPU4572.gds.gz`, seal ring and fill included), CDL and Verilog
  netlists, pinout, bonding plan and test plan
- `TPU4572-main/`: RTL, constraints, OpenROAD-flow-scripts setup, sign-off scripts, implementation
  views and verification reports
- `measurements/v.1.0.0/`: empty until silicon is available

## Sign-off summary (release v.1.0.0)

| Check | Result |
| --- | --- |
| DRC, IHP-Open-PDK KLayout deck, all tables plus `sg13g2_maximal`, density and off-grid | clean on every required rule; only IHP's recommended rules `Pad.fR`, `Pad.kR`, `Pad.d1R` fire, all at IHP's bond pad cells |
| LVS, IHP-Open-PDK KLayout deck | match, with IHP's `sg13g2_io` cells compared as black boxes |
| Static timing, routed parasitics, propagated clocks, slow / typ / fast | 50 MHz met at every corner; worst setup slack 7.06 ns, worst hold slack 0.03 ns past a 0.10 ns margin; fmax about 77 MHz |
| Gate-level simulation of the routed netlist through IHP's pad models | pass, 3 tests, 98 results |
| Logic equivalence, routed vs post-CTS netlist | identical |

Details and logs: `TPU4572-main/verification/`.

## Name of the top cell

The flow builds the chip as `aurora_nano_u_chip` (the RTL top module); the release step
(`TPU4572-main/Flow/scripts/signoff/rename_top.py`) renames the top cell of the GDS and the top
subcircuit and module of the netlists to `TPU4572`, the IP name, so every release view uses the same
top cell. LVS was re-run on the renamed release files.

## Tools and versions

| Item | Version |
| --- | --- |
| PDK | [IHP-Open-PDK](https://github.com/IHP-GmbH/IHP-Open-PDK) commit `e73adb4045731ddec21634146d536380057f6a26` (2026-11-10), SG13G2 |
| Synthesis, place and route, STA | OpenROAD-flow-scripts, Docker image `openroad/orfs@sha256:f9aecc32b6c4557b4744998ac249704057c9962327a0437b569736573cb001a3` (OpenROAD 26Q4-2853-g93e80ffb10, Yosys) |
| DRC, LVS, fill | KLayout 0.30.14 with the IHP-Open-PDK decks and filler macros |
| Simulation | Icarus Verilog 13.0 |

All tools are open source; no proprietary tool was used at any step.

## Reproduce

`./reproduce.sh` clones the PDK at the pinned commit, rebuilds the chip from RTL in the pinned
OpenROAD-flow-scripts image, adds fill, runs STA, DRC and both LVS passes, and writes the release GDS
(`WORK=... ./reproduce.sh` to choose the work folder). It needs docker, git, python3 and KLayout 0.30
with its Python module; about 4 hours on 4 cores.

## Licence

Sources and design data: Apache-2.0 (`LICENSE`). Documentation: CC-BY-4.0 (`LICENSE-docs.md`).
