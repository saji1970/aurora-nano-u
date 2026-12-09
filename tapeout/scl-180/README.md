# Aurora-Nano-U for SCL Mohali 180 nm (India route)

This folder prepares Aurora-Nano-U for fabrication at the Semi-Conductor Laboratory (SCL), Mohali, on its
180 nm CMOS process, through the ChipIN Centre at C-DAC Bengaluru (Chips to Startup programme) or through
the Design Linked Incentive (DLI) scheme.

SCL's process design kit (PDK) is under NDA and is only given to approved participants, so a final SCL
layout cannot be made yet. Everything up to that point is here. Steps that need the SCL PDK are marked
**[needs SCL PDK]**.

## What is in this folder

| Path | Contents | Status |
| --- | --- | --- |
| `rtl/aurora_nano_u_scl_chip.v` | chip top: the unchanged core plus a 16-pad ring with placeholder pad cells | done, simulated |
| `rtl/scl_pad_stubs.v` | behavioural placeholder pads, for simulation only | done |
| `tb/tb_scl_chip.v` | whole-chip testbench through the pad wrapper | pass: 6 tests, 186 results ([log](estimate/scl_chip_sim.log)) |
| `constraints/aurora_nano_u_scl.sdc` | 40 MHz timing constraints | done; pad pin names to update **[needs SCL PDK]** |
| `scripts/genus_synth.tcl` | Cadence Genus synthesis script for the ChipIN EDA grid | template; library paths **[needs SCL PDK]** |
| `estimate/` | 180 nm size estimate using the open GF180MCU library as a stand-in | done |
| `pinout.md`, `bonding-table.xlsx`, `bonding-plan-qfn16.*` | die size, pad ring, QFN-16 package pinout, Excel bonding table, bonding drawing | done |
| `application-guide.md` | how to get a Silicon Number and a shuttle slot through ChipIN or DLI | done |
| `cover-letters.md` | emails to ChipIN, to a partner institute, and a DLI summary | drafts |
| `../common/test-plan.md`, `../common/host_test_pico.py` | silicon test plan and host script, shared with the IHP route | done |

## Sizing for 180 nm

The design does not need to shrink for SCL. The 1 KB weight memory, 8 multiply-accumulates per clock and
SPI interface all stay as they are. What changes is the die size and clock:

| | IHP SG13G2 130 nm | SCL 180 nm (estimate) |
| --- | --- | --- |
| Standard-cell area | 0.95 mm² (38,700 cells) | 1.41 mm² (37,300 cells) using GF180MCU 7-track cells as a stand-in |
| Die | 2.0 × 2.0 mm | **3.0 × 3.0 mm** (a ChipIN standard size) |
| Core voltage | 1.2 V | 1.8 V |
| Clock target | 50 MHz | **40 MHz** |
| Package | QFN from IHP | QFN-16, 7 × 7 mm, chip-on-board (from the ChipIN 3 × 3 mm table) |

Why 3 × 3 mm: at about 60 % placement density the logic needs about 2.4 mm² of core, roughly 1.55 × 1.55 mm.
A 2 × 2 mm die leaves only about 1.2 × 1.2 mm inside a 180 nm pad ring (pads are about 300 to 400 µm deep
including the bond pad and seal ring), which is too small. A 3 × 3 mm die leaves about 2.2 × 2.2 mm.

Why 40 MHz: the IHP synthesis gives a 7.3 ns worst logic path at the slow corner. 180 nm gates at 1.8 V are
roughly 1.5 to 2 times slower, so about 11 to 15 ns before wires, against a 25 ns clock. The GF180MCU
stand-in cells are not a fair timing model at 1.8 V (they are 5 V cells run at 1.62 V and report 115 ns),
so only their area is used. Real timing comes from Genus and Innovus with SCL's libraries **[needs SCL PDK]**.
SPI throughput, not the engine, limits the chip in practice, so 40 MHz costs nothing in testing.

The stand-in estimate is reproducible with `estimate/proxy_synth_gf180.ys` (Yosys plus the GF180MCU
liberty files from the open PDK).

## Steps from here to a fab-ready GDS

| # | Step | Who | Needs SCL PDK |
| --- | --- | --- | --- |
| 1 | Get access: partner institute under C2S, or DLI approval (see `application-guide.md`) | Saji / partner | no |
| 2 | Request a Silicon Number from ChipIN (form to chipin@cdac.in) | partner institute | no |
| 3 | Replace the placeholder pads with SCL I/O cells (input with level shift, 4 mA output, VDD/VSS, IOVDD/IOVSS, corners, fillers) | designer | **yes** |
| 4 | Synthesis in Genus with SCL slow-corner libraries; fix any timing at 40 MHz | designer | **yes** |
| 5 | Gate-level simulation of the netlist with `tb/tb_scl_chip.v` (SCL Verilog cell models) | designer | **yes** |
| 6 | Floorplan 3.0 × 3.0 mm, pad ring at ≥ 90 µm pad pitch, power ring and straps, place, clock tree, route (Innovus) | designer | **yes** |
| 7 | Seal ring tied to VSS, at least 10 µm inside the chip edge; origin at (0,0); grid a multiple of 0.005 µm | designer | **yes** |
| 8 | Rename the top cell to the Silicon Number; stream out GDS as `siliconno_ddmmyyyy_version.gds` | designer | **yes** |
| 9 | DRC and antenna with the SCL runsets (Calibre or PVS), LVS against the Genus netlist, metal fill if required | designer | **yes** |
| 10 | Static timing at all corners (Tempus) and IR-drop check | designer | **yes** |
| 11 | Package GDS and bonding table (Excel) for the 7 × 7 mm QFN-16, using `pinout.md` | designer | **yes** for the package GDS |
| 12 | Submit GDS, checksums, DRC/antenna reports, forms (DTSF, PIS) and lists to ChipIN by email | partner institute | no |
| 13 | Bring-up with `../common/test-plan.md` when packaged chips return (about 10 months after submission) | Saji | no |

## Reproduce the simulation

From the repository root:

```
cd tb && python3 gen_vectors.py 3 6
iverilog -g2005 -o sim_scl ../tapeout/scl-180/tb/tb_scl_chip.v ../rtl/an_spi_slave.v \
  ../rtl/an_mv_engine.v ../rtl/aurora_nano_u.v ../tapeout/scl-180/rtl/*.v
vvp -n sim_scl | tail -2
```
