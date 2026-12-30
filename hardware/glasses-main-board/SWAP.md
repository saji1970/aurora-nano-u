# Swapping our chip for a Qualcomm one

**Goal:** change the chip later by unplugging one small card and plugging in another. **Result: on paper it fits the slim arm.** The wired board in this folder has our chip soldered on, so it has to be redrawn for this. This page is the size study. Our own card is already drawn and wired as a trial: [glasses-chip-card](../glasses-chip-card/README.md).

![Card layout to scale](card.png)

## The two cards

| | Our card | Qualcomm card |
| --- | --- | --- |
| What it is | our RISC-V chip, 2 × 64 MB memory, 8 GB storage, camera bridge, 1.2 V supply, clock | [Beacon W5+ module](https://beaconembedded.com/project/w5som/): Snapdragon W5+ (SW5100P), 2 GB memory, 32 GB storage, Wi-Fi, Bluetooth |
| Size | 27 × 15 × 3.5 mm plugged in (our estimate) | 27 × 15 × 3.27 mm (maker). We allow 3.5 mm plugged in |
| Can be bought | no, we have to build it | yes: [DigiKey Canada](https://www.digikey.ca/en/products/detail/beacon-embeddedworks/SOMW5P-10-1AE4APCR/28377155) showed C$686 each and 79 in stock |
| Software | Aurora OS as built for our chip | its own build: Linux or Android from Beacon, then our apps moved over |

Everything else stays on the main board: battery and charging, camera and display flex, touchpad, buttons, modem, eSIM, gyro, speaker, USB-C.

## Does it fit? (`check_card.py`)

- Depth: 5.2 of the 5.6 mm inside the arm. That leaves only 0.4 mm of air, so small errors matter.
- The board grows from 62 to 71 mm. One screw post in the arm must move back about 11 mm. With that, nothing hits the 3D arm model.
- Every part facing the head must be 0.9 mm or flatter. The buttons become half-sunk ones (Panasonic EVPAN, 1.2 mm in all). We assume 0.8 mm of that stands above the board.
- If it proves too tight, an arm 0.5 mm thicker solves it.

## Do the signals match?

| Signal | Our chip | Snapdragon W5+ | One set of wires? |
| --- | --- | --- | --- |
| Camera | 8-bit parallel | MIPI | yes. The main board carries MIPI only, and our card turns it into parallel with a small bridge chip. See [SUPPLY.md](SUPPLY.md) |
| Display (JBD microLED) | QSPI | MIPI DSI | the projector takes both. Whether on the same pins is not known |
| LTE modem (a non-Chinese one, see [SUPPLY.md](SUPPLY.md)) | USB full speed | USB 2.0 | yes |
| Sound, sensors, buttons | I2S, I2C, 1.8 V inputs | the same kinds | yes, if the module's pins are 1.8 V (not confirmed) |

## How the board knows which chip is in

Two links on the card, read through the plug:

| Link A | Link B | Meaning | Card power |
| --- | --- | --- | --- |
| open | open | no card | off |
| grounded | open | our chip | on |
| open | grounded | Qualcomm | on |
| grounded | grounded | fault | off |

- One small logic gate on the main board reads the links and switches the card's supply. It runs from the board's own 1.8 V, so it decides **before** the card gets power, with no software.
- Every card gets the same battery-level supply and makes its own core voltages. No core voltage crosses the plug, so a card can't get the other one's.
- The software reads the same links and shows the chip's name on the start-up picture.
- Beacon's module is bought ready-made, so we can't add links to it. We pick pins that are already grounded or open on it. If its pin list has no such pins, a jumper on the main board does the job instead.

## Heat (estimate)

An arm of this size can shed about 1 W for a 20 °C rise, counting both faces and ordinary room air. Our chip is estimated at 0.25 W. Beacon publishes no power figure for the module. Live video over LTE is already near 3 W in the worst case, so it must run in short bursts with either card.

## Open points

1. **Beacon's pin list, plug type, supply range and power use.** They are behind a login on [its support site](https://support.beaconembedded.com/). The board can't be wired without the pin list.
2. The plugs look like 2 × 100 pins, 0.4 mm apart (from the photo and DigiKey's "200"). If they are Hirose DF40, they are rated for only 30 plug-ins: fine for changing a chip, not for daily swapping.
3. Our card is very full, but it can be wired: see [glasses-chip-card](../glasses-chip-card/README.md). It needs phone-style laser holes, which cost more.
4. The Snapdragon module has no LTE of its own that we know of, so it uses the board's modem.
