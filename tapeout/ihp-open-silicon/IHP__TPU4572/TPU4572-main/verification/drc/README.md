# DRC

IHP-Open-PDK KLayout DRC (`run_drc.py`, all tables plus `sg13g2_maximal`, density and off-grid on) on
the final layout. The run used the flow's top-cell name `aurora_nano_u_chip`; the release GDS differs
only in that name (`TPU4572`).

* Every required rule is clean, density included (`drc_density.log`).
* Only IHP's recommended rules fire, all at IHP's bond pads: `Pad.fR` (234), `Pad.kR` (576, TopVia2 inside
  IHP's own bond pad cell), `Pad.d1R` (4).
* `drc_full.lyrdb` opens in KLayout's marker browser over the GDS; `drc_run.log` lists every rule and its count.
