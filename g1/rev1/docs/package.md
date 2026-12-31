# Package and pin map, first version

For the [glasses main board](https://github.com/saji1970/aurora-nano-u/pull/27),
so that it can be wired. Made by `tools/pinmap.py`, which is the one place to
change it. [pins.csv](pins.csv) lists every ball with its position, direction,
supply and what it connects to.

**This is a plan for the board, not a finished package.** All pins have their logic
now, except that only one of the two microphones is read. No chip or package has been
ordered.

![Ball map](img/pinmap.png)

| | |
| --- | --- |
| Package | 13 × 13 mm, 256 balls, 16 × 16, 0.8 mm pitch (KiCad `TFBGA-256_13x13mm_Layout16x16_P0.8mm`) |
| Height | 1.2 mm, assumed |
| Signals | 117. 103 on the outer two rings, so they escape on few layers; 14 on the third and fourth, only for a parallel display |
| Sides | left: front flex (camera, display, microphones). Right: memory, storage, modem. Bottom: arm flex, sound, modem power and USB. Top: buttons, SD pads, console, clock |
| Clock | one 48 MHz oscillator for the chip and USB, no PLL |

## Supplies

Each group of pads has its own supply, so a group can match the part it talks to.

| Ball | For | Wanted |
| --- | --- | --- |
| `VDD` | core | 1.2 V on a 130 nm chip |
| `VDDIO_MEM` | RAM | 1.8 V |
| `VDDIO_EMMC` | built-in storage | 1.8 V (3.3 V also works for eMMC) |
| `VDDIO_MODEM` | modem signals | 1.8 V, fixed by the modem |
| `VDDIO_FRONT` | camera, display, microphones | 1.8 V, with a level shifter to 2.5 V in front of the JBD display; 2.5 V also works for the pads |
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
| RAM bus, 10 ns per bit (50 MHz, both clock edges; the chip runs at 48) | one 30 mA pad | works in typical and cold chips; at 85 C and above with slow transistors the high level only reaches 75 to 80 % |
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
- **Display:** a serial one that keeps its picture needs 8 pins (`DISP_SCK`, `DISP_CS_N`, `DISP_D0` to
  `DISP_D3`, `DISP_RST_N`, `DISP_TE`); its commands are a matter of software. The first is the JBD 0.13 inch panel.
  A **parallel display** (16-bit colour, no picture memory) uses the same pins and 14 more: `DISP_SCK` = pixel
  clock, `DISP_CS_N` = DE, `DISP_D0` to `DISP_D15` = RGB565 with `DISP_D15` the highest bit of red, `DISP_D16` = HSYNC,
  `DISP_D17` = VSYNC. `DISP_D5` to `DISP_D17` are switched off unless software uses them, so a board without
  such a display leaves them open or keeps them on ground.
- **Signal voltage of the JBD panel:** 2.4 to 2.6 V, and a high level of at least 0.7 times that (1.68 to 1.82 V),
  so 1.8 V has no margin. A level shifter goes in between. Six signals run one way; `DISP_D1` also carries the
  display's answers, and **`DISP_D4` (ball D5) says which way**: high = chip to display. It follows the pad of
  `DISP_D1` in hardware. The boot ROM switches it on before it asks the display who it is, so this ball must not be
  grounded; a pull-down keeps the shifter pointing at the chip until then. SCK is 24 MHz at most.
  The panel also needs 1.2 V and a negative supply of -1.3 to -3 V, switched on in this order: 2.5 V, 1.2 V, panel
  1.2 V, negative, 1 ms apart, and 5 ms before the first command. A finished module may do all this itself.
- **Fingerprint or iris scanner:** `SPI_SCK`, `SPI_MOSI`, `SPI_MISO`, `SPI_CS_N` on the four corner balls R1, R2,
  T1, T2, with `GPIO28` as interrupt and `GPIO29` as reset. **These four balls were ground before**: a board that
  still grounds them shorts outputs of the chip.
- **USB:** the one USB port belongs to the modem (full speed, 12 Mbit/s, which the
  [EG800Q](https://quectel.com/content/uploads/2024/04/Quectel_EG800Q_Series_Hardware_Design_V1.1.pdf)
  supports). The USB-C socket can charge, but carries no data to the chip.
- **Privacy light:** wire it to the camera's switched supply (`CAM_PWR_EN`), so
  that software cannot run the camera with the light off.
- **Modem power key and reset:** through a transistor each, high = active.

## The pads

`rtl/g1r1_chip.sv` is the whole chip from pad to pad, with IHP's open pads; its self test
passes when driven at the pins (`make chip-test`). What the board should know:

- **No pad has a pull-up or pull-down.** Buttons, both I2C buses, the eMMC and `JTAG_TMS`
  and `JTAG_TDI` need pull-ups on the board; `BOOT0`, `BOOT1`, `JTAG_TCK` and `JTAG_TRST_N`
  need pull-downs. An input left open can burn current and give random edges.
- During and after reset the power and reset lines (`MODEM_PWRKEY`, `MODEM_RESET`,
  `CAM_PWR_EN`, `CAM_RST_N`, `DISP_RST_N`, `SPK_EN`, `MODEM_DTR_N`) are outputs and low.
  `GPIO25` to `GPIO30` and the I2C lines are inputs.
- Any of the buttons, the interrupt lines and the spare pins can interrupt the CPU, with
  5.5 ms debounce where wanted.
- The RAM bus has two pads per signal, for 1.8 V (table above). Both go to the same ball.
- The pad ring is cut into seven parts, one for each group with its own supply; IHP has no
  cell for that, so the parts are simply separated. The protection against static
  electricity between two parts then runs only through the ground of the package. IHP has
  to look at this.
- **Debug port:** the five `JTAG_` pins would give full control over the chip, so the port is
  locked until the boot ROM has started software whose signature allows debugging
  ([secure-boot.md](secure-boot.md)). The pins also reach the tests after manufacture.
- **`RST_N`:** after it goes high the chip waits 65,536 clocks, 1.4 ms, before it starts. The chip also
  resets itself when the supply comes up, but `RST_N` should still come from a supply
  supervisor: only that catches a supply that sags slowly, and only the pin works before the clock runs.
- **Test after manufacture** (`rtl/g1r1_selftest.sv`): in scan mode, which only the JTAG pins can turn on, `CAM_D0` to
  `CAM_D7` are the inputs and `MODEM_DTR_N`, `MODEM_PWRKEY`, `MODEM_RESET`, `SPK_EN`, `CAM_PWR_EN`, `CAM_RST_N`,
  `DISP_RST_N`, `CON_TX` the outputs of the eight chains. It is meant for a test socket, not for a finished board:
  there it would switch the modem and the camera at random.

## Checks

`python3 tools/pinmap.py --check` (or `make pins`) fails if a signal is missing or on
two balls, if its pad in `rtl/g1r1_chip.sv` is missing or points the wrong way, if a port of `rtl/aurora_g1r1_soc.sv` reaches no pin and is not listed
as internal, if two pins use the same port bit, if a fast signal has no ground
within two balls, or if a signal is far from its own supply. It does not check
signal quality, supply current or whether a package maker can bond it.
