# LVS of the release files

Run on `release/v.1.0.0/gds/TPU4572.gds` against `release/v.1.0.0/netlist/TPU4572.cdl` with
IHP-Open-PDK's KLayout LVS (`run_lvs.py`, deep mode).

* `lvs_stock_deck_run.log`: IHP's deck as shipped. It reports a mismatch inside IHP's own `sg13g2_io`
  cells only: their GDS labels split supply rails and leave the substrate unnamed, so they do not match
  the library CDL transistor by transistor.
* `lvs_bb_run.log`, `lvs_TPU4572_blackbox_pads.log`: the same layout with IHP's I/O cells compared as
  black boxes (`sg13g2_lvs_blackbox_pads.patch` on IHP's deck; `../../Flow/scripts/signoff/lvs_blackbox_pads.py`
  writes the matching schematic). Result: **netlists match**. Every standard cell, every core net and
  every core-to-pad connection is compared.
