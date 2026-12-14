# Aurora right-temple touchpad

A 71 × 12 mm flex circuit that turns the outside of the glasses' right temple into a small trackpad. It works as a **mouse**: slide to move a cursor, tap to click, two fingers to scroll. The OS can also switch it to **swipe/tap navigation** (D-pad keys). One Azoteq IQS7211E trackpad controller sits on the flex itself, so only four signals (power, I2C, ready) leave it.

![Parts side, rendered](fab/render_bottom.png)

![Parts side, 3D view](fab/render_iso.png)

Touch-side copper (the side glued to the inside of the temple shell): three long Rx rows and nine Tx columns made of pieces between the rows:

![Touch-side copper](fab/copper_top.png)

## How it is laid out

```
x = 0 ......... 15 | 15.5 .......................................... 70.5 | 71 mm
controller zone    |  touch area: 55 x 8.8 mm, 9 columns x 3 rows
J1, U1, 10 passives|  all electrodes on the top (touch-side) copper;
on the bottom side,|  the bottom copper carries only the Tx feed lines
stiffener on top   |  and short jumpers under the rows
```

- The **x = 0 end goes towards the hinge**. Glue the **top side** (no parts) to the inside of the temple wall; keep the plastic over the touch area 1 mm thick or less, with no air gap.
- All parts are on the **bottom side**, facing into the arm. The board house assembles one side only.
- **Sensor:** a mutual-capacitance grid of 3 Rx rows (0.5 mm strips) and 9 Tx columns (6.1 mm pitch). Rows and columns are on the same copper layer, so a finger takes away the fringe field between them. Each column is four copper pieces between the rows, joined under each row by a bottom-copper jumper with two vias. This avoids stacking Rx over Tx through 25 µm of polyimide, which would couple them far too strongly for the controller to see a finger.
- **Controller:** Azoteq IQS7211E (QFN-20, 3 × 3 mm). It has 13 sense pins, 42 channels and 21 sensing cycles. This pad uses 12 pins (RX2, RX3, RX4 for rows; TX5 to TX12 and TX1 for columns), 27 channels and 18 cycles. The OS driver writes this map into the chip at start-up (`os/kernel/drivers/input/misc/aurora_iqs7211e.h`).
- **Resolution:** the driver sets 2200 × 360 counts, which is 40 counts per mm. The chip interpolates between electrodes, so a 6 mm pitch still gives smooth cursor movement.

### Parts (all 0402 or larger)

| Ref | Part | LCSC | JLCPCB | Why |
| --- | --- | --- | --- | --- |
| U1 | Azoteq IQS7211E001QNR, QFN-20 3×3 mm | C20179547 | Extended | Trackpad controller, I2C address 0x56 |
| J1 | JST SM06B-SRSS-TB, 6-pin 1.0 mm SH, right-angle | C160405 | Extended | Cable to the host |
| C1 | 4.7 µF 0402, Samsung CL05A475MP5NRNC | C23733 | Basic | VDD bulk |
| C2 | 100 pF 0402, Samsung CL05C101JB5NNNC | C1546 | Basic | VDD high-frequency decoupling |
| C3, C4 | 2.2 µF 0402, Samsung CL05A225MQ5NSNC | C12530 | Basic | VREGA, VREGD (internal regulators) |
| R1–R3 | 4.7 kΩ 0402, UNI-ROYAL 0402WGF4701TCE | C25900 | Basic | SDA, SCL, RDY pull-ups to VDD |
| R4–R6 | 470 Ω 0402, UNI-ROYAL 0402WGF4700TCE | C25117 | Basic | Rx series resistors (RF immunity, per datasheet) |

The JLCPCB BOM (`fab/aurora_temple_touchpad_BOM_JLCPCB.csv`) carries these LCSC numbers explicitly, so JLCPCB's auto-match isn't needed. That avoids the wrong 01005 parts it picked on an earlier board.

**Stock check before ordering.** On 2026-12-14, LCSC showed the IQS7211E as **out of stock**. DigiKey had about 6,800 (IQS7211E001QNR, about £0.67 each; marked "not for new designs" there, but it isn't on Azoteq's end-of-life list). If LCSC is still out, use one of these:
1. JLCPCB **Global Sourcing**: add DigiKey part IQS7211E001QNR to the order and JLCPCB fits it.
2. Order the boards with U1 left off, buy 5 chips from DigiKey and fit them with hot air. A 0.4 mm-pitch QFN is hard by hand but doable with flux and a stencil.

The C1546 / C25900 / C25117 / C12530 / C23733 Basic passives were always in stock in the past, but check the live stock too.

### J1 pin map (JST SH, 1.0 mm)

| Pin | Signal | Notes |
| --- | --- | --- |
| 1 | GND | |
| 2 | VDD | 1.8 V to 3.3 V: the host's I/O rail. The pull-ups go to this rail, so I2C runs at the same level |
| 3 | SDA | pins 1-4 follow the Qwiic / STEMMA QT order |
| 4 | SCL | |
| 5 | RDY/MCLR | open-drain, active low: "data ready" interrupt, and pulling it low resets the chip |
| 6 | GND | |

## Hooking it to the QCS8550 dev kit (proof of concept)

### Route A: through a $4 Raspberry Pi Pico, as a USB mouse (start here)

This needs no kernel work, and it works on the dev kit, a phone or a PC.

1. Install CircuitPython 9 on a Pico. Copy `adafruit_hid/` from the CircuitPython library bundle to `CIRCUITPY/lib/`, and copy [`pico/code.py`](pico/code.py) to `CIRCUITPY/code.py`.
2. Wire a JST SH 6-pin pigtail (about $2): J1.1 to GND, J1.2 to 3V3(OUT) (pin 36), J1.3 to GP4, J1.4 to GP5, J1.5 to GP6, J1.6 to GND.
3. Plug the Pico into the kit's USB port. Android or Linux sees an ordinary mouse.

The script sets the chip up the same way the OS driver does and uses the same gestures, so it is also a quick way to test the sensor before touching the kernel.

### Route B: straight onto the kit's I2C, with the Aurora OS driver

1. Find a free **1.8 V I2C bus**, one **GPIO** and a **1.8 V** supply pin on the kit's expansion/low-speed header. The pin numbers are in Thundercomm's C8550 hardware user guide, which comes with the kit; I couldn't find them public.
2. Wire J1.2 to 1.8 V, J1.3/J1.4 to SDA/SCL, J1.5 to the GPIO, and J1.1/J1.6 to GND.
3. Edit `os/kernel/dts/aurora-glasses-overlay.dts`: set the I2C bus label and the GPIO number in `rdy-gpios` (keep `GPIO_ACTIVE_LOW | GPIO_OPEN_DRAIN`), then build the kernel with `CONFIG_INPUT_AURORA_TEMPLE_TOUCH` (see `os/kernel/drivers/input/misc/Makefile`).
4. On boot the driver resets the chip through RDY, checks the product number (1112), loads the sensor map, calibrates and registers `aurora-temple-touch`. Android shows a mouse cursor. To use swipe navigation instead, run `echo dpad > /sys/bus/i2c/drivers/aurora-temple-touch/<bus>-0056/mode`. The `speed` file (1 to 20) sets the cursor speed.
5. If the cursor moves the wrong way, add `aurora,invert-x`, `aurora,invert-y` or `aurora,swap-xy` to the device-tree node.

If `i2cdetect` shows the chip at 0x48 instead of 0x56 (the datasheet gives both in different places), change `reg` in the device tree and `ADDR` in `pico/code.py`.

### Gestures (mouse mode)

| Finger action | Result |
| --- | --- |
| slide one finger | cursor moves |
| tap | left click |
| tap, then touch and slide | drag (button held) |
| two-finger tap | right click, which is **Back** on Android |
| slide two fingers along the temple | vertical scroll |
| slide two fingers up/down | horizontal scroll |
| long press, no movement | assistant key (Pico bridge: right click) |

The logic is in `os/kernel/drivers/input/misc/aurora_touch_pointer.c`. Host tests: `make -C os/kernel/test`.

## Ordering at JLCPCB

### As a flex (for the frame)

Upload `fab/aurora_temple_touchpad_gerbers.zip` and choose **Flex PCB**:

| Setting | Value |
| --- | --- |
| Layers | 2 |
| Thickness | 0.11 mm (25 µm polyimide) |
| Copper | 1/3 oz (12 µm) or 1/2 oz |
| Coverlay | yellow or black, both sides |
| Surface finish | ENIG (the only option for flex) |
| Stiffener | **FR4 0.2 mm on the TOP side**, covering x = 0 to 15 mm (the connector end). The `User_1` Gerber in the zip shows it as a filled area. JLCPCB doesn't read stiffeners from KiCad Gerbers, so also set it in the order form and add a note: "FR4 stiffener 0.2 mm on top side, see User_1 layer". If FR4 isn't offered, use PI 0.25 mm. |
| Stiffener adhesive | tesa 8854 or 3M 9077 |
| 3M adhesive on the touch side | optional: 3M 468 / 9077 over the touch area, to glue it into the temple |

For assembly, add `fab/aurora_temple_touchpad_BOM_JLCPCB.csv` and `fab/aurora_temple_touchpad_CPL_JLCPCB.csv`, and choose **bottom side** assembly. Check rotations in the preview, especially U1's pin-1 dot and J1, because bottom-side rotations are where JLCPCB previews most often go wrong.

The design rules are already inside JLCPCB's flex limits: 0.12 mm tracks and gaps (limit 0.076 mm), 0.3/0.55 mm vias (their standard flex via, no extra charge), and 0.3 mm copper-to-edge (their minimum for a laser-cut edge).

**Rough cost (estimate; check JLCPCB's live quote):** about $15 to $35 for 5 bare flex boards with stiffener, plus about $25 to $50 for assembly (setup, stencil, $3 for each of the two Extended parts, and the parts themselves). That comes to about $40 to $85 plus shipping. Without assembly, add about $5 for 5 chips from DigiKey.

### As thin rigid FR4 (cheapest bench test)

The same Gerbers order as an ordinary 2-layer board: **FR4, 0.4 mm**, any colour, ENIG or HASL. JLCPCB ignores `User_1`. It won't bend, but the temple is nearly flat over this length and it is the cheapest way to check the sensor and the code: about $2 to $8 for 5 boards, plus standard assembly.

## Status

Rev A is placed and routed; the sense lines are hand-routed in `design.py` and Freerouting 2.6 routes power, ground and I2C. KiCad 10 reports **0 DRC violations, 0 unconnected items, 0 schematic-parity issues and 0 ERC violations** (`fab/drc.rpt`, `fab/erc.rpt`).

**Not proven yet:** the sensor's sensitivity through the frame plastic. The geometry follows the usual single-layer mutual-capacitance practice, but the first boards should be tried through a piece of the printed temple before the frame is finalised (Azoteq's free GUI shows the raw channel counts if you have the EV kit's CT210A USB bridge). If a finger through 1 mm of plastic gives too little signal, widen the gaps between rows and columns (`ROW_GAP` in `design.py`) or make the rows narrower, then rebuild.

## Files

| Path | What it is |
| --- | --- |
| `design.py` | the design: parts and LCSC numbers, pin map, electrode geometry, the hand-placed sense-line routes. Edit this, then rebuild |
| `build.py` | turns `design.py` into the KiCad project (same flow as `hardware/nano-u-daughter`, plus generated electrodes, the stiffener drawing, and a controller-zone-only DSN for Freerouting) |
| `symbols/Aurora.kicad_sym` | KiCad symbol for the IQS7211E (QFN-20 pin numbers) |
| `jlc.py` | writes the JLCPCB BOM and placement files |
| `pico/code.py` | CircuitPython USB-mouse bridge for the bench |
| `run.sh` | runs KiCad commands in the `kicad/kicad:10.0` Docker image (Linux, no KiCad installed) |
| `kicad/` | the KiCad 10 project: open `aurora_temple_touchpad.kicad_pro` |
| `fab/` | Gerber zip (with the `User_1` stiffener layer), BOM and placement (KiCad and JLCPCB formats), schematic PDF, ERC/DRC reports, renders, copper plots |

## Rebuilding

On the Mac, with the same tools as the other boards (KiCad 10, Java 25+, the Freerouting 2.6 jar in `~/.local/share/freerouting/`):

```bash
make          # schematic, placed board with electrodes and sense-line routes, DSN
make route    # Freerouting on the controller zone, import, stitching vias, refill
make fab      # ERC, DRC, Gerbers, drill, BOM, placement, PDF, renders, JLCPCB files
```

On Linux, pass `KPY="./run.sh python3" CLI="./run.sh kicad-cli"`. Freerouting's result changes a little from run to run, so re-run `make route` if DRC reports anything. The 3D renders use a stand-in QFN-20 model, because KiCad's library has no 3D model for this exact footprint.
