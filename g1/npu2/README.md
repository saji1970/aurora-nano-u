# Aurora NPU2

The second-generation Aurora AI engine, for the chips after G1 rev 1. It runs a
whole convolutional network by itself from a command list in RAM: 64 INT8
multiply-accumulates per clock, 64 KB of picture memory, one 64-bit memory port.

It is not in the G1 rev 1 chip that is being laid out. [`chip/`](chip) builds a
copy of rev 1 with the engine inside, for simulation: see "Inside the full chip".
No pins change.

## Results

Test network: the person detector of [MLPerf Tiny](https://github.com/mlcommons/tiny)
(MobileNet, 96 x 96 pixels, 7.5 million multiplications, INT8).

| Check | Result |
| --- | --- |
| Against TensorFlow Lite's reference kernels, all 29 layers, 4 test pictures, 2 memory models | every value identical |
| The same, final scores of 400 COCO photos | 400 of 400 identical |
| Gate-level simulation of the synthesized netlist, 1 photo | identical |
| Clocks per photo with the board's RAM chips (rev 1's RAM controller, pin-level RAM model) | 320,441: 6.4 ms at 50 MHz |
| The same network on rev 1's CVA6 core, optimized C, same RAM | 60,944,670: 1.22 s at 50 MHz, 190 times longer |
| Person / no person right on those 400 photos | 79.5 % (158 of 223 people found, 17 false alarms in 177) |
| Size in IHP SG13G2 (130 nm), cells and SRAM macros | 3.3 mm2, of which SRAM 2.37 |
| Trial layout, slow corner (1.08 V, 125 C), wires estimated from global routing | 62 MHz in a block of 2.45 x 2.45 mm (6.0 mm2). **Not finished:** the wiring is still congested, so detailed routing leaves errors |
| Power at 50 MHz, 1.2 V, 25 C, running the network | about 41 mW, estimated from gate-level activity with the cells placed, clock tree and estimated wires (taken from a first, 2.16 x 2.16 mm placement) |

The accuracy is the network's, not the engine's. This small network is only the
engine's test piece; the person detector for the glasses is the next one.

## The person detector

[`nets/person_320x240.tflite`](nets/person_320x240.tflite) looks at the whole camera picture,
320 x 240 pixels, and gives one score per cell of 16 x 16 pixels. So it also says where
people are, and no processor time goes into shrinking the picture first.

| On the 5,000 test photos (COCO val2017, not used in training) | New network | Test piece, 96 x 96 |
| --- | --- | --- |
| Photos with people in which it finds someone | **84.2 %** (2,054 of 2,440) | 67.9 % |
| False alarms in photos without people | **4.2 %** (99 of 2,343) | 6.1 % |
| Right answers | 89.9 % | 80.7 % |
| Multiplications | 198 million | 7.5 million |
| Time in the engine alone, board's RAM chips | 142 ms, 7 pictures per second | 6.4 ms |
| Against TensorFlow Lite, all layers, 2 test pictures | every value identical | every value identical |

217 photos are left out because the only people in them are tiny or cut off. A person counts from
0.5 % of the picture on. How many people it marks depends on their size:

| Part of the picture the person fills | 0.5 to 2 % | 2 to 10 % | 10 to 30 % | more |
| --- | --- | --- | --- | --- |
| Marked | 55 % | 79 % | 91 % | 95 % |

93 % of the places it marks do touch a person. **It still misses people, above all small and
distant ones: it can help someone look, it must not replace looking.** The photos are ordinary
pictures from the web, not pictures from the glasses, by night or in bad weather.

It is MobileNetV1 at half width without its last layers, started from the ImageNet
weights of Keras and trained on 72,000 COCO photos: [`train/`](train). Before it goes into a product, have
the licences of the photos (Flickr users, some non-commercial) and of ImageNet checked, or train it on our own pictures.

## How it works

The chip's RAM gives about 2 bytes per clock. The engine wants 72. So:

* pictures between layers stay on the chip (64 KB in four banks);
* each weight is fetched once and used at every position of the picture;
* the next group of weights is fetched while the present one is in use.

The register map, command format and weight format are at the top of
[`rtl/g1_npu2.sv`](rtl/g1_npu2.sv). `tools/compile.py` turns a TensorFlow Lite file
into a command list and weights. It handles chains of convolution, depthwise
convolution, average pool and fully connected layers.

Pictures that do not fit in the 64 KB are worked on in bands of rows. Several layers
run on one band before the next is loaded, so that little goes through the RAM in
between; `compile.py` looks for the split that costs the fewest clocks. This needed
no change to the engine.

`tools/model.py` predicts clocks for other engine sizes and RAM speeds. It is within
8 % of the RTL simulation at five RAM speeds. Its main finding: with rev 1's RAM,
32 times more multipliers make this network only 1.4 times faster.

## Running it

```
pip install ai-edge-litert tflite numpy pillow
make sim test                # needs verilator; about a minute
python3 tools/check.py --photos DIR --n 400
python3 tools/check.py --net nets/person_320x240.tflite
python3 tools/model.py
make cpu-baseline            # needs `make sim` in ../rev1; about half an hour
```

Size, speed, power and layout use the OpenROAD flow image and the IHP open PDK:

```
D="docker run --rm -v $REPO:$REPO -v $PDK:$PDK -w $PWD -e IHP_PDK=$PDK -e OUT=build/syn openroad/orfs"
$D syn/synth_ihp.sh
$D openroad -exit syn/sta.tcl
make build/npu2sim-gates IHP_PDK=$PDK     # then run it with TRACE=build/activity.vcd
$D -e VCD=build/activity.vcd ... syn/power.tcl
$D syn/layout.sh
```

## Inside the full chip

`chip/` holds only the differences from rev 1: `rev1.patch` for existing files and
`new/` for new ones. `tree.sh` puts the copy together in `build/chip/g1/rev1`,
`save.sh` writes changes made there back to the patch.

* The engine is one more device on the bus (0x4304_0000, interrupt 13) and one more
  client of the RAM, with the lowest priority, so the display and the camera go first.
  The small NPU of rev 1 stays: the self test and "find red" use it.
* `new/sw/linux/drivers/aurora_npu2.c` (`/dev/aurora-npu2`) loads a network once and then
  runs it. The engine reads and writes RAM by itself, so the driver checks every
  command and refuses lists that point outside their own buffer.
* Aurora OS answers "is there a person in view?", says where, and draws a box around
  each place: camera picture, engine, answer.

Results of 26 December 2026, 12 COCO test photos, rev 1 at 50 MHz, everything in simulation:

| Test | Result |
| --- | --- |
| Engine and network in the chip without an OS, pin-level RAM model | 12 of 12 photos: all 300 scores identical to TensorFlow Lite, 7,075,424 clocks (142 ms) |
| Aurora OS on Linux, quick RAM model | 12 of 12 answers, best scores and numbers of places identical, 6.45 to 6.49 M clocks |
| Aurora OS on Linux, pin-level RAM model | 3 of 3 photos identical, 7.39 to 9.22 M clocks (148 to 184 ms): 5 to 6 pictures per second |
| `npu2-check`: command lists that reach outside their memory | all 12 refused |
| Rev 1's own self test with the engine in the chip | pass |

* The pin-level Linux figure is the one to plan with. The display and the camera use the
  same RAM and go first, so the engine waits, up to 30 % longer than alone.
* The chip runs the network exactly, and the network itself is still wrong on 4 of these
  12 photos: three people missed, and one photo without a labelled person, of a dressed-up
  figure in a chair, taken for a person.
* A place is not a person: in photo 9378 one man gets two boxes and Aurora OS says
  "people on the left and ahead". Do not use the number of boxes to count people.

* Linux was put into RAM directly here, not started from the eMMC.

```
cd chip
make test  PY=python PHOTOS=DIR     # the engine inside the chip, without an OS
make linux PY=python PHOTOS=DIR     # SRC=... for existing linux, opensbi, busybox sources
make boot  PY=python PHOTOS=DIR SIM=g1r1sim-fast   # or without SIM for the pin-level RAM model
```

## Not done

* Live use: one picture per question for now, no video.
* Tested on pictures from the glasses' own camera, in the dark, in rain. Following a person
  from picture to picture.
* Residual additions, attention
  layers (language models), INT4 weights. Only kernels of 1 x 1 and 3 x 3 have been tested.
* Clock gating: the engine should cost almost nothing between pictures, and does not yet.
* A clean layout. The metal layers under the SRAM macros are not free for wiring, so the macros need a better
  arrangement by hand. At 2.16 x 2.16 mm detailed routing stopped improving at about 35,000 errors. No DRC or LVS yet.
