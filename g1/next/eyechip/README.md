# The eye chip

A small chip of its own between the camera of the glasses and a bought processor: it sees people, and the processor never
gets the camera's picture. What it does, its pins and what it aims at: [SPEC.md](SPEC.md). January 2027, simulation only.

It is the block in [`../eye`](../eye) made into a chip: real pins, the camera's raw format, SPI, photos on a camera port, a burnt-in
fingerprint of the detector, its own way to the camera's settings, a check that the lamp burns, a start at power-on. AI
engine (`g1/npu2`) and SHA-256 are unchanged.

| File | |
|---|---|
| `rtl/g1e_chip.sv` | the chip with its pins |
| `rtl/g1e_core.sv` | everything behind the pins, with the list of registers |
| `rtl/g1e_camera.sv`, `g1e_bin.sv` | the camera's pins; 2 x 2 pixels of the colour filter become one for the detector |
| `rtl/g1e_gate.sv`, `g1e_lamp.sv` | the only way out for a picture; the lamp and the check that it burns |
| `rtl/g1e_i2c.sv`, `g1e_spi.sv`, `g1e_reset.sv` | camera settings, processor, power-on |
| `sim/`, `tools/check.py` | a processor, a camera, a lamp and a switch around the pins; a Python model to compare with |
| `formal/`, `syn/` | proofs; size in three open factory kits |

## Results

* **Detector.** Six photos through the camera's pins: all 300 squares as TensorFlow Lite says, in every one. Seven looks a second at
  20 camera pictures a second. Loading the detector over SPI takes 30 million clocks, 0.6 s, once after power-on.
* **Photos.** 35 photos read back from the camera port and compared with a Python model: every byte, the statement and SHA-256 right.
* **What must not work, does not.** A detector, threshold or fuse that does not fit, a camera that does not answer, a lamp that is
  dead, bridged or dies in the middle, lines or pictures that are too short, an old map, software asking for uncovered
  people alone: `results/tests.txt`.
* **Proofs**, `results/proof.txt`: no output pin has raw pixels, the engine or its memory behind it, except through three named gates; what
  the gates let through is proved for any picture and any length of time. Ten deliberate leaks are all found.
* **Size.** Logic 1.24 mm2 in IHP 130 nm, 0.13 mm2 in a 45 nm kit, 0.01 mm2 in a 7 nm kit, before layout, and 785 KB of memory: `results/area.txt`.
* **Camera.** The detector needs a colour sensor: with a black and white one it finds 80 % instead of 86 to 87 %, at the same false
  alarms: `results/camera.txt`.

## What this does not say

* The detector misses about one in eight photos with people, and who is missed is not covered. Faces close to the edge of a grey
  square are protected by one more square all around, not by more.
* No real camera, lamp or processor has been connected. The camera's settings list is an example.
* The proofs are about the wiring in the source. They say nothing about opening the chip, measuring its current, or tapping the camera's cable.
* No layout, no power figure from the circuit, no test structure for production.

## Run

    make sim && make test PHOTOS=<folder with at least 6 .jpg>      # half a minute
    make prove                                                      # ten seconds
    make area                                                       # docker, one minute

Camera comparison: `tools/camera_kind.py`. In the simulation the power-on reset and the lamp's times are shortened (`Makefile`).
