# Aurora-Nano-U IHP SG13G2: pinout and bonding plan

![Bonding plan](bonding-plan-qfn24.png)

* Die: 2.0 × 2.0 mm (1999.6 µm seal ring). 16 IHP SG13G2 I/O pads with 70 × 70 µm bond pads, 4 per side,
  pad centres at 567, 854, 1141 and 1428 µm along each edge.
* Supplies: VDD 1.2 V core (sg13g2_IOPadVdd/Vss), IOVDD 3.3 V pads (sg13g2_IOPadIOVdd/IOVss).
  Tie VSS and IOVSS together on the board.
* Signal pads: sg13g2_IOPadIn for inputs, sg13g2_IOPadOut4mA for outputs.
* Package: IHP ships bare dies by default and offers QFN or open-lid QFN with 24 to 64 pins on request.
  The plan below uses QFN-24 with the corner pins of each side left unconnected; with a bare die, bond
  straight to the test PCB using the same pad table.

## Die pads

| Side | Pad (left to right, or bottom to top) | Pad cell |
| --- | --- | --- |
| North (top) | spi_sck, VDD, VSS, spi_cs_n | In, Vdd, Vss, In |
| East (right) | spi_mosi, IOVDD, IOVSS, spi_miso | In, IOVdd, IOVss, Out4mA |
| South (bottom) | clk, VDD, VSS, rst_n | In, Vdd, Vss, In |
| West (left) | irq_done, IOVDD, IOVSS, busy | Out4mA, IOVdd, IOVss, Out4mA |

## QFN-24 bonding table

| Pin | Signal | Pin | Signal | Pin | Signal | Pin | Signal |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | NC | 7 | NC | 13 | NC | 19 | NC |
| 2 | busy | 8 | clk | 14 | spi_mosi | 20 | spi_cs_n |
| 3 | IOVSS | 9 | VDD | 15 | IOVDD | 21 | VSS |
| 4 | IOVDD | 10 | VSS | 16 | IOVSS | 22 | VDD |
| 5 | irq_done | 11 | rst_n | 17 | spi_miso | 23 | spi_sck |
| 6 | NC | 12 | NC | 18 | NC | 24 | NC |

Pins 1 to 6 are on the left side (top to bottom), 7 to 12 on the bottom, 13 to 18 on the right and
19 to 24 on the top, counted counter-clockwise from pin 1, viewed from the top. The same table is in
`bonding-table-qfn24.csv`. IHP asks for the bonding plan as a drawing with the layout image in the
centre and pin 1 marked; `bonding-plan-qfn24.svg` is that drawing.
