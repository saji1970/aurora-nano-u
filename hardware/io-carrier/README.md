# Aurora glasses POC I/O carrier board

The first real PCB for the glasses. It is a small two-layer board, 55 × 16 × 0.8 mm, that sits in the right arm beside the ODM Android main board used for the route B proof of concept ([build package](../../docs/glasses-build-package.md)). It carries the parts the ODM board does not have:

| Block | Parts | Connects to the ODM board as |
| --- | --- | --- |
| Buttons | 4 × C&K KMR2 (power, camera, volume up, volume down) with 100 kΩ pull-ups to 1.8 V (the power key uses the PMIC's own pull-up) | `PWR_KEY`, `CAM_KEY`, `VOL_UP`, `VOL_DN` |
| Fold / in-case sensor | TI DRV5032FB Hall switch, 1.8 V | `HALL_INT` |
| Privacy LED | TI TPS22917 load switch on the camera's 2.8 V rail; a white LED fed from VBAT through an MMBT3904 whose base is driven only by the switched camera rail, so the LED is lit whenever the camera has power and no software can turn it off | `CAM_2V8_IN`, `CAM_2V8_SW`, `CAM_PWR_EN` |
| Touchpad | 6-pin 0.5 mm FPC connector for the temple touchpad flex (the Azoteq IQS7211E controller sits on that flex, beside its sensor pattern), 2.2 kΩ I²C pull-ups | `TP_SDA`, `TP_SCL`, `TP_RDY`, `TP_RST` |
| Charging and USB | four pogo pads on the underside (VBUS, D−, D+, GND) at 2.5 mm pitch for the Mill-Max magnetic connector, ST USBLC6-2SC6 ESD protection | `VBUS`, `USB_DP`, `USB_DN` |
| Temperature | 2 × Murata 10 kΩ NTC: one on the skin side, one against the battery | `NTC_SKIN`, `NTC_BATT` (PMIC ADC) |
| Main connector | Hirose FH12-24S-0.5SH, 24-pin 0.5 mm FPC, pin map in `design.py` | — |

![Top of the routed board](fab/render_top.png)

The SoC, memory, modem and display board itself is not something to lay out in-house: it needs a 10–12 layer HDI board and the chip vendor's reference files. For the POC it comes from the ODM, as the build package plans.

## Files

| Path | What it is |
| --- | --- |
| `design.py` | the design: every part, its real part number, pin-to-net map and position on the board. Edit this, then rebuild |
| `build.py` | turns `design.py` into the KiCad project (schematic, PCB, ground pours, net classes) |
| `kicad/` | the KiCad 10 project: open `aurora_io_carrier.kicad_pro` in KiCad to view or edit |
| `fab/` | what a board house needs: Gerber zip, drill files, BOM, pick-and-place file, schematic PDF, ERC and DRC reports, 3D renders |

## Status

Rev A is routed on two layers with ground pours on both sides stitched by vias. KiCad 10 reports 0 DRC violations and 0 unconnected items, and the board matches the schematic (the only parity note is the load switch's unused CT pin). ERC has the one intended QOD note below.

## Rebuilding

Needs KiCad 10 (`brew install --cask kicad`), and for the autorouter Java 25 or later (`brew install openjdk`) and the [Freerouting](https://github.com/freerouting/freerouting/releases) jar in `~/.local/share/freerouting/`.

```bash
make          # schematic, placed board, Specctra DSN
make route    # Freerouting, then import the traces and refill the ground pours
make fab      # ERC, DRC, Gerbers, drill, BOM, placement, PDF, renders
```

Hand edits made in KiCad are overwritten by `make`. Once the board is being refined by hand, stop regenerating and treat the files in `kicad/` as the source.

## Ordering

Upload `fab/aurora_io_carrier_gerbers.zip` to JLCPCB or PCBWay: 2 layers, 0.8 mm, any colour, HASL or ENIG. For assembled boards add `fab/aurora_io_carrier_bom.csv` and `fab/aurora_io_carrier_pos.csv` (the board house may ask to match its own part numbers and check rotations).

## Before ordering, check

- **FPC pin map.** The 24-pin map to the ODM board is our own proposal. Once the ODM board and its schematic arrive, change `J1_PINS` in `design.py` to match the ODM's connector, or make a short adapter flex.
- **Buttons.** KMR2 switches press from the top. If the arm needs buttons pressed from the side, swap in a side-actuated switch footprint.
- **Volume buttons.** The build package puts volume on the left arm. On this board all four buttons sit together, which is fine for the bench and first fit; move `SW3`, `SW4` to a left-arm flex later.
- **One ERC note.** The load switch's quick-discharge pin (QOD) is tied to its output, as TI's datasheet recommends; KiCad flags that pin pairing, and it is intended.
