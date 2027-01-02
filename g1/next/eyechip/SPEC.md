# The eye chip: what it is

A small chip that sits between the camera of the glasses and a processor that is bought. Saji said yes to it on 2 January
2027. It has three jobs:

1. **See.** It looks for people five to seven times a second, by itself, while the processor sleeps, and wakes it when somebody is there.
2. **Keep pictures private.** The processor never gets the camera's picture. It gets a map of 300 squares ("a person is here"),
   and photos it asks for, in which people are grey.
3. **Prove it.** A photo leaves only while the lamp burns, every photo has a fingerprint (SHA-256), and people are shown only if
   the wearer holds a real switch. The design is open and these points are proved on it, not promised.

It is not a processor, runs no software, and stores no photos.

## Connections

| Pins | To | What |
|---|---|---|
| `cam_pclk`, `cam_vsync`, `cam_href`, `cam_d[7:0]` in, `cam_mclk` out | camera | 8 bit parallel, 640 x 480, one byte per pixel straight from the colour filter, up to 8 MHz |
| `cam_scl`, `cam_sda` | camera | the chip sets up the camera itself; the processor has no way to it |
| `spi_sck`, `spi_cs_n`, `spi_mosi`, `spi_miso`, `irq` | processor | control, map, fingerprints, loading; SPI mode 0, writes up to 6 MHz, reads up to 4 MHz |
| `pic_pclk`, `pic_vsync`, `pic_href`, `pic_d[7:0]` out | processor | photos, in the form of an ordinary parallel camera |
| `lamp` out, `lamp_sense` in | recording lamp | `lamp_sense` must be low while the lamp is off and high while current really flows through it |
| `allow_switch` in | the wearer's switch | never a pin that software can drive |
| `clk` 48 MHz, `reset_n`, supply | | one clock, no PLL |

34 signals and about 12 supply pins. The registers are described at the top of `rtl/g1e_core.sv`, the SPI commands in `rtl/g1e_spi.sv`.

**Camera.** A small colour sensor of the kind of the Himax HM0360 (Taiwan): 640 x 480, 8 bit parallel, 14 mW at 60 pictures a second by its
[preliminary data sheet](https://cdn.sparkfun.com/assets/d/2/9/9/7/Pre-HM0360_DS_preliminary_v04__Ltd._-1.pdf), less when slower. It must be the **colour** version: see `results/camera.txt`.
Not tried on a real one. Photos therefore have 0.3 megapixels. A sharper camera talks MIPI, which needs a bought block in the chip.

**Processor.** Any with SPI and a parallel camera port. One that only takes MIPI cameras needs a bridge chip for the photos, such as
[Toshiba's TC358748](https://toshiba.semicon-storage.com/ap-en/product/assp/interface-bridge/detail.TC358748XBG.html) (7 x 7 mm; it takes 8 bit raw pictures).

## What the processor's software could try, and what the chip does about it

| Attempt | Answer |
|---|---|
| Load a detector that never sees anybody | The chip has the fingerprint of the right one burnt in (256 bits). Another detector, threshold or camera setting: it does nothing at all until the next reset |
| Turn the camera dark for the detector, or mirror it between looking and recording | The camera's settings are in the checked list and the chip sends them itself |
| Use an old map, so that people have walked out of the grey | A map older than a fixed number of pictures counts as "people everywhere" |
| Record while the lamp is covered by tape | Not noticed. The chip notices a lamp that is cut off, taken out or bridged, not one that is painted over |
| Ask for people uncovered | Needs the wearer's switch in the same moment, is valid for one photo and is written in its statement |
| Read the chip's memory, listen to when it is finished, write after locking | There is no way, `formal/` |

Two of these, the detector and the camera's settings, were still open in `../eye`.

## Size and power it aims at

* Made in 22 nm, 3 mm2 or less (about 1.7 x 1.7 mm). Most of it is memory: 784 KB. See `results/area.txt` for the logic.
* 10 mW or less while seeing, without the camera. An estimate; it has not been calculated from the circuit.

## Open

* The burnt-in fingerprint means one detector for the life of the chip. Updates need a signature check, which the SHA-256 block
  can carry (hash-based signatures, FIPS 205), and a key. The same would sign photos.
* The test of the memories after production must only answer good or bad, and no test port may read flip-flops once the fuses are burnt.
* The camera's real settings list, tried on a real sensor. The list here is an example.
* Every camera of the glasses has to go through such a chip, otherwise the promise is empty.
* A review by an independent chip designer, before any factory is paid.
