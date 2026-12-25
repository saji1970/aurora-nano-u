# Package and pin map, first version

For the [glasses main board](https://github.com/saji1970/aurora-nano-u/pull/27),
so that it can be wired. Made by `tools/pinmap.py`, which is the one place to
change it. [pins.csv](pins.csv) lists every ball with its position, direction,
supply and what it connects to.

**This is a plan for the board, not a finished package.** The 8 pins marked
"to build" have no logic behind them yet, and no chip or package has been ordered.

![Ball map](img/pinmap.png)

| | |
| --- | --- |
| Package | 13 × 13 mm, 256 balls, 16 × 16, 0.8 mm pitch (KiCad `TFBGA-256_13x13mm_Layout16x16_P0.8mm`) |
| Height | 1.2 mm, assumed |
| Signals | 99, all on the outer two rings, so they escape on few layers |
| Sides | left: front flex (camera, projector, microphones). Right: memory, storage, modem. Bottom: arm flex, sound, modem power and USB. Top: buttons, SD pads, console, clock |
| Clock | one 48 MHz oscillator for the chip and USB, no PLL. The design is tested at 50 MHz, so the clock settings in the software change with it |

## Supplies

Each group of pads has its own supply, so a group can match the part it talks to.

| Ball | For | Wanted |
| --- | --- | --- |
| `VDD` | core | 1.2 V on a 130 nm chip |
| `VDDIO_MEM` | RAM | 1.8 V |
| `VDDIO_EMMC` | built-in storage | 1.8 V (3.3 V also works for eMMC) |
| `VDDIO_MODEM` | modem signals | 1.8 V, fixed by the modem |
| `VDDIO_FRONT` | camera, projector, microphones | 1.8 V; the projector's level is not confirmed |
| `VDDIO_SYS` | buttons, sound, I2C, SD, console | 1.8 V or 3.3 V |
| `VDD_USB` | USB | 3.3 V |

**1.8 V looks possible, but only in simulation so far.** The open pad library for
the 130 nm process
([sg13g2_io](https://github.com/IHP-GmbH/IHP-Open-PDK/tree/main/ihp-sg13g2/libs.ref/sg13g2_io))
is characterised by IHP for 3.0 to 3.6 V only. We simulated the pads transistor by
transistor at 1.8 V with a 20 pF load (`layout/pads.sh`, results in
`layout/pads.csv`):

| Signals | Pad | Result at 1.8 V |
| --- | --- | --- |
| all inputs | any | work in every corner, below 1 ns of delay |
| RAM bus, 10 ns per bit (50 MHz, both clock edges) | one 30 mA pad | works in typical and cold chips; at 85 C and above with slow transistors the high level only reaches 75 to 80 % |
| the same | two 30 mA pads side by side | works in every corner |
| the same, 12.5 ns per bit (40 MHz) | one 30 mA pad | works in every corner |
| projector and built-in storage, 20 ns per bit | 16 mA | works in every corner |
| slow signals, 100 ns per bit | 4 mA | works at slow transistors and 125 C, the worst case |

A signal rises up to 4.4 ns later than it falls, which eats into the time window
of the RAM bus. Before a production run IHP has to confirm that its pads may be
used at 1.8 V, and a test chip should prove it. Until then the board keeps room for
level shifters.

## Choices the board should know about

- **RAM part:** the S80KS5123 on the board speaks octal xSPI. Its sister, the
  **S80KS5122**, speaks HyperBus, which the open-source controllers use. Take the
  S80KS5122, and check that its balls match. Both chips share one bus with one
  select each: 14 pins instead of 26, at the cost of half the speed.
- **Display:** QSPI only, 8 pins. There is no parallel RGB on the package, so the
  bridge chip (U7) goes away. The port speaks the commands of the JBD panel, a
  Chinese part; another projector needs other commands or other pins.
- **USB:** the one USB port belongs to the modem (full speed, 12 Mbit/s, which the
  [EG800Q](https://quectel.com/content/uploads/2024/04/Quectel_EG800Q_Series_Hardware_Design_V1.1.pdf)
  supports). The USB-C socket can charge, but carries no data to the chip.
- **Privacy light:** wire it to the camera's switched supply (`CAM_PWR_EN`), so
  that software cannot run the camera with the light off.
- **Modem power key and reset:** through a transistor each, high = active.

## What the chip still has to get

| | Pins waiting for it |
| --- | --- |
| Debug port | 5 |
| Modem flow control, camera clock | 3 |
| GPIO with direction and interrupts | I2C (4), buttons (6), interrupts (4), spare (6, of which GPIO26 and GPIO27 read the compute card's ID links). Today GPIO has 32 inputs and 32 outputs, no direction and no interrupt |
| Pad ring: UART serial lines, input synchronisers, tri-state pads | most of the rest |

## Checks

`python3 tools/pinmap.py --check` (or `make pins`) fails if a signal is missing or on
two balls, if a port of `rtl/aurora_g1r1_soc.sv` reaches no pin and is not listed
as internal, if two pins use the same port bit, if a fast signal has no ground
within two balls, or if a signal is far from its own supply. It does not check
signal quality, supply current or whether a package maker can bond it.
