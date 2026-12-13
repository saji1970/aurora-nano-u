# TPU4572-main

Implementation of the Aurora-Nano-U chip.

| Folder | Contents |
| --- | --- |
| `rtl/` | Verilog: `aurora_nano_u_chip.v` (pad ring and top), `aurora_nano_u.v` (core), `an_mv_engine.v` (matrix-vector engine), `an_spi_slave.v` |
| `constraints/sdc/` | `constraint.sdc`, 50 MHz, 0.25 ns setup and 0.10 ns hold uncertainty |
| `Flow/scripts/ORFS/` | OpenROAD-flow-scripts design folder: `config.mk`, `pdn.tcl`, `post_pdn.tcl`, `global_connect.tcl`, seal ring |
| `Flow/scripts/signoff/` | fill, STA, CDL, DRC and LVS scripts (`signoff.sh` runs them in order), LVS black-box patch, `rename_top.py` |
| `synthesis/` | Yosys netlist (gzip) and cell statistics |
| `PlaceAndRoute/` | extracted SPEF (gzip) and final SDC; the routed netlists and GDS are in `../release/v.1.0.0/` |
| `testbenches/` | RTL and chip testbenches, vector generator with the Python golden model, Raspberry Pi Pico host script |
| `verification/` | DRC (`drc_full.lyrdb` opens in KLayout over the GDS), LVS logs, STA report, LEC logs, routed gate-level simulation log |

## Rebuild

1. Copy `Flow/scripts/ORFS/*` and `rtl/*.v` to `flow/designs/ihp-sg13g2/aurora_nano_u/` (RTL under
   `rtl/`) and `constraints/sdc/constraint.sdc` beside `config.mk` in OpenROAD-flow-scripts, then run
   `make DESIGN_CONFIG=./designs/ihp-sg13g2/aurora_nano_u/config.mk`.
2. Run `Flow/scripts/signoff/signoff.sh` with `OUT` (flow output folder), `PDK` (IHP-Open-PDK
   `ihp-sg13g2` with submodules) and `SRC` (the design folder) set. It adds fill (IHP's filler macros,
   then `tight_metal_fill.drc` and `tight_gatpoly_fill.drc`), then runs STA, DRC and both LVS passes.
3. `python3 Flow/scripts/signoff/rename_top.py in.gds TPU4572.gds TPU4572` makes the release GDS.
