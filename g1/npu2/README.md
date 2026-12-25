# Aurora NPU2

The second-generation Aurora AI engine, for the chips after G1 rev 1. It runs a
whole convolutional network by itself from a command list in RAM: 64 INT8
multiply-accumulates per clock, 64 KB of picture memory, one 64-bit memory port.

It is **not connected to the G1 rev 1 chip yet**. It uses the same memory port as
rev 1's image block and 32-bit registers, so it can take one arbiter input and the
address window of the present NPU. No pins change.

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

The accuracy is the network's, not the engine's: a larger network finds more people.
The photos are from COCO val2017; the network may have seen some of them in
training, so do not quote 79.5 % as a product figure.

## How it works

The chip's RAM gives about 2 bytes per clock. The engine wants 72. So:

* pictures between layers stay on the chip (64 KB in four banks);
* each weight is fetched once and used at every position of the picture;
* the next group of weights is fetched while the present one is in use.

The register map, command format and weight format are at the top of
[`rtl/g1_npu2.sv`](rtl/g1_npu2.sv). `tools/compile.py` turns a TensorFlow Lite file
into a command list and weights. It handles chains of convolution, depthwise
convolution, average pool and fully connected layers whose layers fit in 64 KB.

`tools/model.py` predicts clocks for other engine sizes and RAM speeds. It is within
8 % of the RTL simulation at five RAM speeds. Its main finding: with rev 1's RAM,
32 times more multipliers make this network only 1.4 times faster.

## Running it

```
pip install ai-edge-litert tflite numpy pillow
make sim test                # needs verilator; about a minute
python3 tools/check.py --photos DIR --n 400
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

## Not done

* Connection to the rev 1 chip, Linux driver, use from Aurora OS.
* Layers that do not fit in 64 KB (larger pictures), residual additions, attention
  layers (language models), INT4 weights. Only kernels of 1 x 1 and 3 x 3 have been tested.
* Clock gating: the engine should cost almost nothing between pictures, and does not yet.
* A clean layout. The metal layers under the SRAM macros are not free for wiring, so the macros need a better
  arrangement by hand. At 2.16 x 2.16 mm detailed routing stopped improving at about 35,000 errors. No DRC or LVS yet.
