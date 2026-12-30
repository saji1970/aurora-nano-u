# Glasses main board

Can the RISC-V chip ([g1/rev1](https://github.com/saji1970/aurora-nano-u/pull/29)) and everything around it fit in the glasses frame? **On paper, yes, in the slim arms (8 mm thick, 20 mm tall), with an LTE modem.** A 5G module is too tall for them.

![Layout to scale](layout.png)

The left-arm board is fully wired in KiCad, but **it cannot be ordered yet**: the chip has no real package. See [what must be settled first](#must-be-settled-before-ordering). Nothing here has been built or tested on hardware.

![The wired board](wiring.png)

**Next step:** a plug-in chip card, so the chip can be swapped for a Qualcomm one. It fits on paper: [SWAP.md](SWAP.md). Our own card is wired as a trial: [glasses-chip-card](../glasses-chip-card/README.md). The redraw also replaces the parts from Chinese companies: [SUPPLY.md](SUPPLY.md).

## What was checked

| Check | Result |
| --- | --- |
| 142 parts on a 62 × 17 × 0.8 mm board, both sides (`place.py`, KiCad 10) | no overlaps, nothing over the edge except the buttons and USB-C, which must reach through the wall |
| Wiring: 127 nets on 10 layers (`route.sh`) | every connection made, 0 KiCad design-rule errors. The rules are JLCPCB's published limits |
| Thickness with parts | 4.8 mm of the 5.6 mm inside the arm |
| Collision with the printed arm and lid, from the 3D frame model (`check_frame.py`) | 0.00 mm³ for the board, the arm battery, the speaker and the touchpad |
| Ear batteries | **do not fit the frame as drawn today**: 135 mm³ of each cell sticks out. Making the ear tip 14 mm tall instead of 8 mm fixes it |

## Where things go

| Place | Parts |
| --- | --- |
| Left arm | main board: chip, 2 × 64 MB HyperRAM (S80KS5122), 8 GB eMMC (EMMC08G-CT32), LTE modem (Quectel EG800Q), eSIM, charger and power (nPM1300), gyro (LSM6DSV16X), speaker amplifier, USB-C; six buttons along the top edge: power, volume +, volume −, home, back, enter |
| Right arm | touchpad ([temple-touchpad](https://github.com/saji1970/aurora-nano-u/pull/22), 55 × 12 mm sensing area), 280 mAh battery (501640), speaker |
| Ear pieces | one 501045 battery each, about 180 mAh (estimate) |
| Front | camera (OV5640 class, 8-bit parallel), microLED projector and its lens, two microphones, privacy light, LTE antenna along the brow |

Assumed or estimated sizes: chip package 13 × 13 × 1.2 mm (up to 15 × 15 mm would still fit the board's height), the speaker, the camera module, and the outline of the projector.

## The microLED

JBD [Hummingbird Mini II](https://www.jb-display.com/product_des/5.html): green, 640 × 480, 30° field of view, 0.15 cm³, 0.3 g, about 60 mW. It is a projector only. It also needs a lens with a waveguide in it, matched to the projector, and that sets the shape of the front. JBD publishes no price and sells by enquiry.

It takes MIPI or QSPI. The board uses QSPI, straight from the chip, and the chip has a QSPI port for it that passes its tests in simulation.

## Battery life (estimate, `power.py`)

640 mAh in total, about 2.1 Wh usable. The figures are for the planned non-Chinese projector and modem ([SUPPLY.md](SUPPLY.md)). The chip is taken as 0.25 W: its trial layout gives 0.12 W for the core in simulation, and we add as much again for its pads, camera and image blocks. Nothing has been measured.

| Use | Power | Time |
| --- | --- | --- |
| Display on, connected, camera off | 0.6 W | about 3.5 h |
| Display and camera on | 1.0 W | about 2 h |
| Live video over LTE with a weak signal | 3.0 W | about 40 min |

The last row draws about 910 mA. The cells are rated for 640 mA together (1C), so continuous video in a weak signal needs higher-rate cells or a lower bit rate.

## LTE or 5G

| | Module | Fits |
| --- | --- | --- |
| LTE Cat 1 bis | EG800Q, 17.7 × 15.8 × 2.4 mm, up to 10 Mbit/s down and 5 up | slim arm |
| 5G RedCap | [RG255AA](https://www.quectel.com/product/5g-redcap-rg255aa-series/), 32 × 29 × 2.4 mm | only the large arms (12 to 13 mm thick, 34 to 40 mm tall) |

## How it is wired

[circuit.py](circuit.py) is the netlist: every pin of every part, with the values. The chip's pins come from its first pin map ([pins.csv](pins.csv), copied from `g1/rev1/docs`). The other pins come from the makers' datasheets: [EG800Q](https://quectel.com/content/uploads/2024/04/Quectel_EG800Q_Series_Hardware_Design_V1.1.pdf), [nPM1300](https://docs.nordicsemi.com/r/bundle/ps_npm1300/page/pin.html-qfn32), [S80KS5122](https://www.infineon.com/assets/row/public/documents/10/49/infineon-s80ks5122-1.8-v-512-mbit-hyperbus-interface-hyperram-self-refresh-dram-datasheet-cn.pdf), [153-ball eMMC](https://files.pine64.org/doc/datasheet/pinephone/Kimtigo_fbga153_16_32_64_eMMC_datasheet_v1.3.pdf).

| Supply | Made by | Feeds |
| --- | --- | --- |
| battery | three cells in parallel | the modem directly (it can draw 2 A), the power chip |
| 1.8 V, 3.0 V | nPM1300 | memory, storage, sensors, chip pads; eMMC core and USB pads |
| 1.2 V | TPS62A01 | chip core |
| 2.8 V, switched | TLV75528, turned on by the chip | camera **and** the privacy light, so the camera cannot run with the light off |

- The power button works through the nPM1300, so it starts the glasses from fully off. A diode keeps the battery voltage off the chip's pin.
- USB-C charges the glasses. It carries no data: the chip's one USB port goes to the modem.
- 16 test pads on the head side give access for the first start: SD card, console, debug, start-up choice and modem rescue.

The board has 10 layers: parts and signals outside, two ground planes, one 1.8 V plane, one shared by the battery and 1.2 V, and four signal layers inside. 8 layers left about 30 connections open. Tracks and gaps are 0.09 mm. Vias are 0.25 mm with a 0.1 mm hole, because 0.15 mm holes left too little room. The rules follow [JLCPCB's published limits](https://jlcpcb.com/capabilities/pcb-capabilities) for tracks, vias, hole to copper (0.2 mm) and board edge. The 0.1 mm hole costs extra and needs a board of 1 mm or less. Ask them to confirm 10 layers at 0.8 mm. One via sits inside a pad of the power chip (pin 23), so order vias filled and capped.

Freerouting left one connection open. `close.cpp` closed it by moving four other signals. It tries random orders, so a new run can come out different: `route.py import` lists what Freerouting left open.

## Must be settled before ordering

1. **The chip.** No package has been ordered, and 8 of its 99 signals have no logic behind them yet.
2. **1.8 V pads.** The board assumes them. The open 130 nm pads are specified for 3.3 V. In simulation they also work at 1.8 V, but IHP has to confirm that (`g1/rev1/docs/package.md`). Otherwise level shifters are needed, because the 64 MB memory only exists at 1.8 V.
3. **The projector and camera connector.** The 40-pin order is ours. The flex to the front, the projector's supply voltages and signal level, and the camera module are not chosen.
4. **eSIM pin order**, taken from the MFF2 standard from memory: check it against the SIM you buy.
5. **Modem spacing.** Quectel asks for 3 mm around the modem and a battery track at least 2 mm wide. There is about 0.5 mm around it here, and the battery runs in a plane.
6. No protection against static on USB-C, the SIM or the antenna yet. The fuel gauge does not see the modem's current, because the modem is fed straight from the battery.
7. **No controlled impedance.** The antenna line should be 50 Ω and the USB pair 90 Ω; both were routed as ordinary tracks. The memory bus is not length-matched.
8. **Thin supply tracks.** Supplies were widened wherever there was room, but parts of them are still 0.09 mm wide. The worst is the 3.0 V converter's coil track, about 16 mm long. It should be short and wide, and needs rework by hand.
9. A review by an experienced board designer, and signal checks on the memory bus, the supplies and the antenna line. Those have not been simulated.

## What the frame still needs

Taller ear tips (above), slots for the buttons and USB-C in the left arm, and a new front once the lens is chosen.

## Run it

```
./run.sh python3 place.py      # KiCad in Docker: parts only, placement.json, fit check
./route.sh 30                  # the same, then all wiring with Freerouting in Docker (about 35 minutes)
pip install cadquery && python3 check_frame.py
python3 power.py && python3 draw.py
```
Change a part's size or position in `parts.py`, and the arms in `arms.py`.
