# Glasses main board (placement study)

Can the RISC-V chip ([g1/rev1](https://github.com/saji1970/aurora-nano-u/pull/29)) and everything around it fit in the glasses frame? **On paper, yes, in the slim arms (8 mm thick, 20 mm tall), with an LTE modem.** A 5G module is too tall for them.

![Layout to scale](layout.png)

This is a placement, not a board you can order. It has no wiring, because the chip has no final package or pin map yet.

## What was checked

| Check | Result |
| --- | --- |
| 128 parts on a 62 × 17 × 0.8 mm board, both sides (`place.py`, KiCad 10) | no overlaps, nothing over the edge except the buttons and USB-C, which must reach through the wall; KiCad design-rule check: 0 errors |
| Thickness with parts | 4.8 mm of the 5.6 mm inside the arm |
| Collision with the printed arm and lid, from the 3D frame model (`check_frame.py`) | 0.00 mm³ for the board, the arm battery, the speaker and the touchpad |
| Ear batteries | **do not fit the frame as drawn today**: 135 mm³ of each cell sticks out. Making the ear tip 14 mm tall instead of 8 mm fixes it |
| Room to route the tracks | **not checked**. The outer side is 87 % full, so it needs about 8 layers and fine vias, which costs more than a simple board |

## Where things go

| Place | Parts |
| --- | --- |
| Left arm | main board: chip, 2 × 64 MB HyperRAM (S80KS5123), 8 GB eMMC (EMMC08G-CT32), LTE modem (Quectel EG800Q), eSIM, charger and power (nPM1300), gyro (LSM6DSV16X), speaker amplifier, USB-C; six buttons along the top edge: power, volume +, volume −, home, back, enter |
| Right arm | touchpad ([temple-touchpad](https://github.com/saji1970/aurora-nano-u/pull/22), 55 × 12 mm sensing area), 280 mAh battery (501640), speaker |
| Ear pieces | one 501045 battery each, about 180 mAh (estimate) |
| Front | camera (OV5640 class, 8-bit parallel), microLED projector and its lens, two microphones, privacy light, LTE antenna along the brow |

Assumed or estimated sizes: chip package 13 × 13 × 1.2 mm (up to 15 × 15 mm would still fit the board's height), the speaker, the camera module, and the outline of the projector.

## The microLED

JBD [Hummingbird Mini II](https://www.jb-display.com/product_des/5.html): green, 640 × 480, 30° field of view, 0.15 cm³, 0.3 g, about 60 mW. It is a projector only. It also needs a lens with a waveguide in it, matched to the projector, and that sets the shape of the front. JBD publishes no price and sells by enquiry.

It takes MIPI or QSPI, and our chip puts out parallel RGB. The board has room for a small bridge (iCE40UP5K). A QSPI display port in our chip would remove that part.

## Battery life (estimate, `power.py`)

640 mAh in total, about 2.1 Wh usable. The chip's 0.4 W is a guess; no one has measured it.

| Use | Power | Time |
| --- | --- | --- |
| Display on, connected, camera off | 0.7 W | about 3 h |
| Display and camera on | 1.0 W | about 2 h |
| Live video over LTE with a weak signal | 2.9 W | about 45 min |

The last row draws about 880 mA. The cells are rated for 640 mA together (1C), so continuous video in a weak signal needs higher-rate cells or a lower bit rate.

## LTE or 5G

| | Module | Fits |
| --- | --- | --- |
| LTE Cat 1 bis | EG800Q, 17.7 × 15.8 × 2.4 mm, up to 10 Mbit/s down and 5 up | slim arm |
| 5G RedCap | [RG255AA](https://www.quectel.com/product/5g-redcap-rg255aa-series/), 32 × 29 × 2.4 mm | only the large arms (12 to 13 mm thick, 34 to 40 mm tall) |

## What the chip still needs for this board

1. A final package and pin map. Count: about 13 pins per HyperRAM bus plus one select per chip, 11 for eMMC, 12 for the camera, 8 for the display over QSPI (28 over RGB), 6 for the modem's UART, 2 more for its USB, 5 for sound, 6 buttons, and a few interrupts.
2. A HyperRAM controller, and an eMMC controller. Neither exists in rev 1.
3. Pins that work at 1.8 V for the memory, the eMMC and the modem. If the pads are 3.3 V only, use 3 V HyperRAM, which comes in smaller sizes, and level shifters.
4. I2C can be done in software on two GPIO pins (touchpad, gyro, charger, camera setup).

## What the frame still needs

Taller ear tips (above), slots for the buttons and USB-C in the left arm, and a new front once the lens is chosen.

## Run it

```
./run.sh python3 place.py      # KiCad in Docker: board, placement.json, fit check
pip install cadquery && python3 check_frame.py
python3 power.py && python3 draw.py
```
Change a part's size or position in `parts.py`, and the arms in `arms.py`.
