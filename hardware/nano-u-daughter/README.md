# Aurora-Nano-U daughter board

A small two-layer board, 36 × 13 × 0.8 mm, that carries the Aurora-Nano-U NPU test chip inside the glasses frame, beside the QCM8550/QCS8550 main board. It is a low-power AI helper: the main board loads a small model over SPI, starts a run, and gets an interrupt when it finishes. Wake-word detection or a simple gesture are what fit in the chip's 1 KB of weight memory.

![Populated board, labelled](fab/render_labeled.png)

![Populated board, 3D view](fab/render_populated_iso.png)

## What is on it

| Block | Parts | Why |
| --- | --- | --- |
| Link to the main board | J1, Hirose FH12-12S-0.5SH, 12-pin 0.5 mm FPC, cable enters from the short end | SPI (SCK, MOSI, MISO, CS), interrupt, busy, reset, enable, VBAT and the host's 1.8 V I/O rail on one small flex |
| Level shifter | U2, TI TXS0108ERGYR (VQFN-20, 3.5 × 4.5 mm) | The QCM8550's GPIO is 1.8 V and the chip's pads are 3.3 V. Seven of the eight channels are used. OE is held low by R2/C13 for about 10 ms after enable, so both supplies are up before the shifter turns on |
| The chip | U1, Aurora-Nano-U, QFN-24 4 × 4 mm (IHP SG13G2 bonding plan in `tapeout/ihp-sg13g2/pinout.md`) | 100 nF on each VDD and IOVDD pin, 1 µF bulk on VDD. **Not assembled by the board house**; soldered by hand when the chip arrives |
| Clock | Y1, Seiko Epson SG-210STF 40 MHz (X1G0041710150, LCSC C256001), 3.3 V CMOS, 2.5 × 2.0 mm, with a 33 Ω series resistor | 40 MHz is the SCL design target and 80 % of the IHP target (50 MHz), so the first silicon is not run at its limit. SPI must run at 1/8 of this clock or slower (5 MHz) |
| Power | U3 TLV75533 (VBAT → 3.3 V), U4 TLV75512 (3.3 V → 1.2 V core) | U3 is switched by the host's `NANO_EN`, so the whole board draws nothing when the helper is off. U4 is fed and enabled by 3.3 V, so the pads (IOVDD) always come up before the core (VDD), as the silicon test plan asks |
| Current measurement | R3, R4: 0 Ω links in IOVDD and VDD | Lift one and solder an ammeter across it for the power figures (test plan step 8) |

All 24 parts are on the top side (23 assembled by the board house, plus the chip), so the board house assembles one side only. The bottom is a solid ground pour.

### FPC pin map (J1)

| Pin | Signal | Pin | Signal |
| --- | --- | --- | --- |
| 1 | VBAT (3.0 to 5.5 V) | 7 | SPI_MISO |
| 2 | GND | 8 | SPI_MOSI |
| 3 | SPI_SCK | 9 | NANO_IRQ (high when a run finishes) |
| 4 | VIO (host I/O rail, 1.8 V; 1.2 to 3.6 V works) | 10 | NANO_RST_N |
| 5 | SPI_CS_N | 11 | NANO_EN (high turns the board on; 100 kΩ pull-down) |
| 6 | NANO_BUSY | 12 | GND |

MISO is always driven by the chip (no tri-state), so give it its own SPI bus or chip-select-gated buffer on the main board; it cannot share a bus with other SPI devices.

## Status

Rev A is placed and routed on two layers by Freerouting 2.6 with ground pours on both sides stitched by vias. KiCad 10 reports **0 DRC violations, 0 unconnected items, 0 schematic-parity issues and 0 ERC violations** (`fab/drc.rpt`, `fab/erc.rpt`).

## What depends on the final chip package

The board is drawn for the **IHP SG13G2 chip in the QFN-24 bonding plan** from the tape-out package (the SMACD 2027 / IHP Open-Silicon route, with a 1.2 V core). Some of that is not decided yet:

- **QFN size.** IHP ships bare dies by default and offers QFN-24 or open-lid QFN on request. The footprint here is the common 4 × 4 mm, 0.5 mm pitch QFN-24 with a 2.6 mm exposed pad. If IHP's QFN-24 has another body size or pad, change the `footprint` of `U1` in `design.py` and rebuild. The pin numbers stay the same.
- **Bare die.** If the dies come back unpackaged, this board can't take them directly. Either get them packaged (IHP's QFN option, or a local packaging house), or make a chip-on-board variant with bond pads in place of the QFN pads (the bonding table is the same).
- **SCL 180 nm chip.** That one comes in a 7 × 7 mm QFN-16 with 1.0 mm pitch and a 1.8 V core. Set `CHIP = "scl"` in `design.py` (this switches U4 to the TLV75518 1.8 V LDO), draw a QFN-16 7 × 7 mm footprint and symbol from `tapeout/scl-180/pinout.md`, and re-place U1: the board needs to grow to about 40 × 14 mm for the bigger package.
- **Clock.** If the chip passes the 50 MHz sweep, Y1 can be swapped for a 50 MHz part in the same footprint.

## Bench bring-up before it goes in the frame

Plug a 12-pin 0.5 mm FPC into J1 and a cheap FH12-12 to 2.54 mm breakout on the other end. Wire it to a Raspberry Pi Pico as in `tapeout/common/test-plan.md`: Pico 3.3 V to VIO, Pico VSYS (5 V) to VBAT, a GPIO to NANO_EN, and the SPI, IRQ, BUSY and reset pins. `tapeout/common/host_test_pico.py` then runs unchanged; the level shifter is transparent at 3.3 V on both sides.

## Files

| Path | What it is |
| --- | --- |
| `design.py` | the design: every part, its part number, pin-to-net map and position. Edit this, then rebuild |
| `build.py` | turns `design.py` into the KiCad project (same flow as `hardware/io-carrier`, plus the project symbol library and do-not-place parts) |
| `symbols/Aurora.kicad_sym` | KiCad symbol for the Aurora-Nano-U chip (QFN-24 pin numbers) |
| `jlc.py` | writes the JLCPCB-format BOM and placement files, leaving the chip out |
| `kicad/` | the KiCad 10 project: open `aurora_nano_u_daughter.kicad_pro` |
| `fab/` | Gerber zip, drill files, BOM, placement files (KiCad and JLCPCB formats), schematic PDF, ERC and DRC reports, renders |

## Rebuilding

On the Mac, same tools as the I/O carrier (KiCad 10, Java 25+, Freerouting 2.6 jar in `~/.local/share/freerouting/`):

```bash
make          # schematic, placed board, Specctra DSN
make route    # Freerouting, then import the traces, add stitching vias, refill the pours
make fab      # ERC, DRC, Gerbers, drill, BOM, placement, PDF, renders, JLCPCB files
```

On Linux without KiCad installed, the `kicad/kicad:10.0` Docker image runs the same steps (see the top of the `Makefile`). Freerouting 2.1 crashes on this board; use 2.6. Hand edits made in KiCad are overwritten by `make`.

The populated renders show the chip and use a stand-in 3D model for the oscillator; the plain `render_top.png` and `render_bottom.png` from `make fab` show the board as the board house delivers it, with the chip pads empty.

## Ordering (cheapest route)

Upload `fab/aurora_nano_u_daughter_gerbers.zip` to JLCPCB: 2 layers, 0.8 mm, any colour, HASL lead-free (ENIG is nicer for the 0.5 mm QFN pads if the price difference is small). For assembled boards, add `fab/aurora_nano_u_daughter_BOM_JLCPCB.csv` and `fab/aurora_nano_u_daughter_CPL_JLCPCB.csv`; the BOM carries explicit LCSC part numbers (all checked in stock on 2026-12-14; passives are JLCPCB Basic 0402 parts), so JLCPCB's auto-match is not needed. Check rotations in its preview, especially U2, Y1 and J1. If the oscillator runs out, HELE S2H040000F3CHC-T (C253928) is a 3.3 V 40 MHz 2520 alternative with the same standard pinout (1 OE, 2 GND, 3 OUT, 4 VDD).

Rough cost for 5 boards: about $2 to $5 for the bare boards, plus about $8 assembly setup, a few dollars for stencil and parts, and $3 for each "extended" part JLCPCB doesn't keep loaded (probably the shifter, the LDOs, the oscillator and the connector). Expect roughly $35 to $50 for 5 assembled boards plus shipping. Check JLCPCB's live quote before ordering.

## Before ordering, check

- **Main-board side.** The QCM8550 board needs a matching 12-pin FPC connector and a free SPI bus, two GPIO outputs (EN, RST), two GPIO inputs (IRQ, BUSY), VBAT and its 1.8 V rail. Once the ODM board's schematic is in hand, match J1's pin order to it or make a short adapter flex.
- **TXS0108E package.** The schematic uses KiCad's TSSOP-20 (PW) symbol on the VQFN-20 (RGY) footprint. TI gives the same pin numbers for both, but confirm against the current datasheet before ordering.
- **Fit in the frame.** 36 × 13 × about 2 mm with the FPC connector (the tallest part). It sits in the arm next to, or end-to-end with, the 65 × 17 mm main board; fix it with a foam pad or a dab of adhesive. There are no mounting holes.
