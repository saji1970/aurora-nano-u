# Aurora-Nano-U SCL 180 nm: pinout and bonding table

![Bonding plan](bonding-plan-qfn16.png)

* Die: 3.0 × 3.0 mm including seal ring (ChipIN standard size). Origin (0,0) at the lower-left corner.
* Package: chip-on-board QFN-16, 7 × 7 mm, 1.0 mm lead pitch (ChipIN option for 3 × 3 mm dies).
* 16 pads, 4 per side, the same order as the IHP chip, so one test board layout serves both
  (only the VDD regulator changes). Pad pitch is far above the 90 µm minimum.
* Supplies: VDD 1.8 V core, IOVDD 3.3 V pads. VSS and IOVSS are separate on the die; tie them together on
  the board. The seal ring connects to VSS, as ChipIN requires.
* Pad cells: SCL 3.3 V I/O library **[needs SCL PDK]**: inputs with level shifters to the 1.8 V core,
  outputs at 4 mA (or the smallest drive SCL offers).

| QFN pin | Die side | Signal | Type | Notes |
| --- | --- | --- | --- | --- |
| 1 | left (west) | busy | output | high while the engine runs |
| 2 | left | IOVSS | ground | pad ring ground |
| 3 | left | IOVDD | power | 3.3 V pad supply |
| 4 | left | irq_done | output | high when a run finishes |
| 5 | bottom (south) | clk | input | system clock, 40 MHz design target |
| 6 | bottom | VDD | power | 1.8 V core |
| 7 | bottom | VSS | ground | core ground |
| 8 | bottom | rst_n | input | active-low reset |
| 9 | right (east) | spi_mosi | input | SPI data in |
| 10 | right | IOVDD | power | 3.3 V pad supply |
| 11 | right | IOVSS | ground | pad ring ground |
| 12 | right | spi_miso | output | SPI data out, always driven |
| 13 | top (north) | spi_cs_n | input | SPI chip select, active low |
| 14 | top | VSS | ground | core ground |
| 15 | top | VDD | power | 1.8 V core |
| 16 | top | spi_sck | input | SPI clock, mode 0 |

Pins are counted counter-clockwise from pin 1 at the top of the left side, viewed from the top. The same
table is in `bonding-table.csv`; ChipIN asks for it as an Excel file together with the package GDS.
