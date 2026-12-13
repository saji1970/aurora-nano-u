# TPU4572 release v.1.0.0

First release, for the IHP Open-Silicon MPW.

* `gds/TPU4572.gds.gz`: final layout, top cell `TPU4572`, 1999.6 µm seal ring, IHP filler plus extra
  metal and GatPoly fill. Uncompressed MD5 in `gds/TPU4572.gds.md5`.
* `netlist/TPU4572.cdl`: full-chip CDL (top subcircuit followed by the IHP standard-cell, I/O and
  bond-pad subcircuits) used for LVS.
* `netlist/TPU4572.v.gz`: routed Verilog netlist.
* `doc/`: pinout, QFN-24 bonding plan (drawing and table), silicon test plan.

Sign-off on these exact files: DRC clean on all required rules, LVS match (I/O cells as black
boxes), timing met at 50 MHz in all corners. See the top-level `README.md`.
