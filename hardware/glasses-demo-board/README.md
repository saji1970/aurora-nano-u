# Aurora glasses demo board

One board with every control and sensor of the glasses on it. Plug it into a
laptop with a USB-C cable and it works with no driver: the touchpad is a mouse,
the buttons are keys, the camera is a webcam, and the gyro and lidar show on a
web page. It does not need the Aurora-Nano-U chip.

![The board](fab/render_top.png)

**Status, 2026-12-24:** designed, routed and checked (0 DRC errors, 0 ERC errors,
board matches schematic). The firmware compiles. Nothing has been built or tested
on hardware yet.

**Size:** 100 x 80 mm, 4 layers, 1.6 mm. That is a desk board for demos and for
writing software. It does not fit in the arm of the glasses.

## What is on it

| Part | What it is | On the laptop |
| --- | --- | --- |
| LAPTOP port (J1) | USB-C, power and data, through a 4-port hub (CH334F) | the board |
| USB 2 port (J2) | second USB-C, for an accessory, limited to 0.68 A | whatever is plugged in |
| Touchpad | 56 x 26 mm of copper on the board, one finger | mouse: move, tap, tap-drag, long press = right click, right edge = scroll |
| Six buttons | VOL+, VOL-, POWER, HOME, BACK, ENTER | volume up and down, F7, Home, Esc, Enter |
| Camera (J3) | connector for an OV2640 module, 24-pin 0.5 mm | "Aurora Camera", 640 x 480, about 15 pictures a second |
| Gyro (U12) | LSM6DSV16X gyro and accelerometer | demo page |
| Lidar (U14) | VL53L5CX laser distance sensor | demo page |
| Projector (J5) | 2 x 6 header: power, brightness, small-display data | see below |
| Nano-U chip | U13 is the chip's own footprint; J4 takes the [daughter board](../nano-u-daughter) | demo page says if it answers |
| Controller (U1) | ESP32-S3-WROOM-1-N16R8 | |

Hold POWER for two seconds to switch the board off, press it to switch on again.
Hold BACK and ENTER for three seconds to change between laptop keys and Android's
own Home, Back and Power keys. The board remembers the choice.

## Jumpers

A jumper cap on the two pins switches that part on. Take it off and the part has no
power. The gyro, lidar, touchpad and projector jumpers each have a red LED that shows the part
is on. The camera's LED is by its connector and is wired to the camera's own supply, so it is
lit whenever the camera is.

| Jumper | Part |
| --- | --- |
| JP1 | USB 2 port |
| JP2 | Camera |
| JP3 | Gyro |
| JP4 | Lidar |
| JP5 | Touchpad |
| JP6 | Projector |
| JP7 | Nano-U: 1-2 = daughter board on J4, 2-3 = chip on U13, no cap = off |

Fit the chip or the daughter board, not both. The daughter board needs an ordinary
**same-side** 12-pin 0.5 mm flat cable (contacts on the same side at both ends). With an
opposite-side cable 5 V lands on ground, so check the cable before you plug it in.

## Lidar: what it can and can't do

The VL53L5CX measures distance in an 8 x 8 grid, 64 distances, over a square view of
about 45 degrees, roughly 10 times a second, up to 4 m. White things indoors are seen
from about 2 to 4 m, dark things and sunlight cut that a lot. It is good for "something
is 60 cm ahead on the left", hand gestures and focus. It is **not** a scanning lidar: it
does not make a detailed 3D scan or map of a room.

## Projector

| J5 pin | | J5 pin | |
| --- | --- | --- | --- |
| 1 | 5 V, up to 0.68 A | 2 | ground |
| 3 | 3.3 V | 4 | ground |
| 5 | SPI clock | 6 | SPI data |
| 7 | SPI select | 8 | data/command |
| 9 | reset | 10 | brightness (PWM, 3.3 V) |
| 11 | I2C data | 12 | I2C clock |

- **The board can** power a display, set its brightness, and draw text on a small SPI
  screen (firmware is written for a 240 x 240 ST7789).
- **The board can't** send full video. The ESP32-S3 has no HDMI or MIPI output. For a
  waveguide projector the picture goes from the laptop's HDMI port to the projector's own
  driver board. Open the demo page, move it to the projector's screen and choose *Open
  projector view*.
- **Recommended:** Array Optical Waveguide Module with HDMI board, Style F, full colour,
  800 x 480: [AliExpress](https://www.aliexpress.us/item/3256812667681024.html), $210.69 plus
  $8.75 shipping on 2026-12-24. Ask the seller for the supply voltage and current, and
  whether it has a brightness input. The listing gives neither. If it needs more than
  0.68 A at 5 V, power it from its own supply. HDMI cables are not wired to J5.

## Try it

1. Load the software: hold POWER while you plug in the cable, then
   `esptool --chip esp32s3 write_flash 0x0 firmware/release/aurora_demo_board.bin`.
   Unplug and plug in again. Do it with the camera unplugged the first time.
2. Fit the jumper caps you want.
3. Open [demo/index.html](demo/index.html) in Chrome or Edge and choose *Connect board*.
   *Show sample data* shows the page without a board.

Use a laptop USB-C port. With the projector and an accessory on USB 2 the board can draw
close to 2 A, more than an old USB-A port gives.

The serial port sends one JSON object per line and takes `status`, `mode android`,
`mode laptop`, `bright 0-100`, `text <line> <words>` and `touch` (raw touchpad readings,
for tuning `TOUCH_ON_FRACTION` in `firmware/main/touchpad.c` on the first board).

## Cost

`python3 cost.py [made] [assembled]`, from LCSC part prices and JLCPCB's published
assembly fees on 2026-12-24. Bare-board price and shipping are estimates. Tax and duty
are extra.

| | |
| --- | --- |
| Parts for one board | about $22 |
| 5 bare boards, 2 of them assembled, shipped | about $160 |
| 5 boards, all assembled, shipped | about $240 |
| OV2640 camera module | about $5 to $6 |
| Seven jumper caps (2.54 mm) | under $2 |

Most of the cost of a small order is JLCPCB's $3 feeder fee for each of 19 part types.
The lidar is the dearest removable part ($7.26). JLCPCB may ask for Standard assembly
because of the lidar or gyro, which adds about $50.

## Order files

In `fab/`: `aurora_demo_board_gerbers.zip`, `aurora_demo_board_BOM_JLCPCB.csv`,
`aurora_demo_board_CPL_JLCPCB.csv`. Choose 4 layers, 1.6 mm, ENIG, assemble the top side.
On the placement preview check pin 1 of U1, U4, U7, U8, U12, U14, J1 to J4 and the
LEDs, because KiCad and JLCPCB sometimes disagree about rotation.

## Files

| | |
| --- | --- |
| `design.py` | parts, connections, placement: the one place to edit |
| `makelib.py` | touchpad copper, lidar and camera-connector footprints |
| `build.py` | writes the KiCad schematic and board, and the router's input |
| `route.sh` | routes with Freerouting in Docker |
| `Makefile` | `make`, `make route`, `make fab` |
| `firmware/` | ESP-IDF 5.5 project: `idf.py build` |
| `demo/` | the web page |
| `models.py` | simple shapes for the pictures |

`firmware/components/vl53l5cx/vl53l5cx_*` is ST's driver, used under its BSD-3-Clause
option. The USB ID is Espressif's development one and has to be replaced before the board
is sold.
