# Our chip on a plug-in card

The first half of the swappable board ([why](../glasses-main-board/SWAP.md)): our RISC-V chip, its memory, storage and supplies on a 27 × 15 mm card, the size of Beacon's Snapdragon W5+ module.

![Both faces of the card](card.png)

**Result:** all 68 parts fit and every connection is made, with 0 KiCad errors. This is a trial, not a board to order: the real pin order of the plug has to copy Beacon's module, and we don't have its pin list.

| Check | Result |
| --- | --- |
| Parts | 68, nothing overlaps, 1.2 mm high outside and 1.2 mm on the plug side (1.5 mm is free there) |
| Wiring | 111 nets, 10 layers, 0 open |
| KiCad's design rules | 0 errors, 205 warnings: 199 are holes stacked on holes (meant so), 1 is two holes of one camera line too close together (to fix at the redraw), 5 are print and leftover copper |
| Other plug orders | three random pin orders were also wired in full, 0 errors. So Beacon's order should be possible too |
| Pins used on the plug | 56 signals, 3 camera pairs, 1 USB pair, 8 supply pins, 42 grounds; 86 of 200 stay free |

## What it costs to make

Ordinary holes through the whole card did not work: about 40 connections stayed open, because parts on one face block the holes of the other. So the card uses holes as in phones: 0.1 mm laser holes in the outer layers, 0.15 mm buried holes in the core, some stacked and filled. Board makers call this 1+8+1 HDI. It costs much more than an ordinary board and needs a quote. The main board without the chip should not need it.

## How the main board knows which card is in

Not drawn yet; it belongs on the main board. Two links on the card, `ID0` and `ID1`, are pulled up to the main board's own 1.8 V, which is on before the card.

| ID0 | ID1 | Card | Card power |
| --- | --- | --- | --- |
| open | open | none | off |
| grounded | open | ours (a 0 Ω link on this card grounds ID0) | on |
| open | grounded | Qualcomm | on |
| grounded | grounded | fault | off |

- One XOR gate (TI SN74AUP1G86) reads the links and drives a load switch ([TI TPS22965](https://www.ti.com/document-viewer/lit/html/SLVSBJ0F/specifications): on above 1.1 V, 6 A).
- The switch passes only the battery-level supply (`VCARD`). The card makes its own 1.2, 1.8 and 3.0 V, so no card can get another card's voltage.
- The main board's 1.8 V pull-ups for buttons and buses must be switched together with the card, or they would feed an unpowered chip through its pins.
- The chip reads the same links on GPIO26 and GPIO27, so the start-up picture can name it.

## Still open

1. Beacon's pin list, plug part and height. The plug here is a Hirose DF40 with 2 × 100 pins, a guess from a photo.
2. The camera bridge's balls H8, J8 and J9 were read from text. Check them against Toshiba's drawing. It takes a 6 to 40 MHz clock, so it runs from the camera clock.
3. JTAG_TMS and JTAG_TDI need a pull-up and JTAG_TCK a pull-down on the main board. The chip has none inside, and the card is full.
4. Some capacitors sit up to 5 mm from the pins they serve. The supplies, the memory bus and the camera pairs have not been simulated, and the pairs are not matched for impedance or length.
5. The chip's 13 × 13 mm package is still an assumption.

## Run it

```
python3 circuit.py             # netlist check and the list of plug signals
./build.sh                     # place, route, KiCad check: under a minute (KiCad runs in Docker)
ORDER=mixed ./build.sh         # the same with a random plug order (mixed2, mixed3 ... for others)
```
The placing and routing code is shared with the main board: `place.py`, `route.py` and the router [weave.cpp](../glasses-main-board/weave.cpp).
