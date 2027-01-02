# The eye: a camera and an AI engine behind one wall

First working piece of the next Aurora chip, made only for glasses. December 2026, simulation only.

The camera's pixels go straight into the AI engine and its own memory. The rest of the chip, software
included, learns two things only:

1. **The map.** One bit for each of the 300 cells of the picture: is there a person here? It comes at a time
   set by the camera, not by the engine. If the engine is late or fails, every cell counts as a person.
2. **A photo that was asked for.** The recording lamp and the pixel gate are the same flip-flop. Cells with a
   person, and the cells next to them, are plain grey. A statement (picture number, map, fingerprint of the
   detector) goes in front, and SHA-256 runs over every byte.

   The wearer can allow people to be seen (decided by Saji, 1 January 2027: "Covered unless the wearer allows it"). It
   holds for one photo, needs the request of the software **and** a switch on the glasses wired to the eye (`allow_key`),
   and is written into the photo's statement. Software alone cannot do it.

`rtl/g1n_eye.sv` is the block with its registers, `rtl/g1n_gate.sv` the pixel gate, `rtl/g1n_sha256.sv` the hash. The AI
engine is `g1/npu2`, unchanged. `chip/` puts the eye on a Chipyard chip with one medium BOOM.

The same block as a small chip with pins of its own, which closes two gaps of this one: [`../eyechip`](../eyechip).

## Results

| | First chip (`g1/rev1`) | Eye |
|---|---|---|
| External RAM traffic to look at one 320 x 240 picture | 3,690 KB: 3,540 by the engine (measured), 150 by the camera (picture size) | **0** (measured) |
| Clocks per picture | 7.08 million | 6.54 million, of which part is waiting for the camera's rows |
| Multiplier clocks per picture | 5.4 million | 5.4 million |
| Traffic inside the eye per picture | | 2,549 KB read and 715 KB written in its memory, 277 KB read and 150 KB written in the camera ring |
| On-chip memory | 64 KB in the engine | 64 KB + 684 KB + 16 KB |
| Answers | same as TensorFlow Lite | same on 6 of 6 photos, all 300 cells |

So the gain is that RAM and processor can sleep. The engine does not get much faster, and it does the same arithmetic.

Logic in IHP 130 nm, before layout: 0.41 mm2 for everything around the engine (`results/area-*`), 0.93 mm2 for the engine.
The 700 KB of memory would take about 24 mm2 in that process, so the full eye needs 22 nm or a smaller detector.

Photos in RAM were compared byte by byte: right pixels, people covered, hash and statement as computed by Python. A RAM
that is busy four clocks out of five, a detector that is too slow, and writes after the lock are tested as well.

### On a chip with one medium BOOM

`results/boom-chip.txt`: the processor loads the eye, then sleeps. Two pictures later (13.3 million clocks) it is woken
because a person is there. In that time it was awake for 156 clocks and 16 instructions, and the RAM port moved nothing.
It then asked for a photo; all pixels, the map and the interrupt were right. Loading the detector takes 2.1 million clocks,
once after power-on. (After this run the two memories of the eye were moved into a module of their own and the wearer's
switch was added; the tests above and the proofs were repeated after that, this run was not.)

## Proof

`make prove`, about ten seconds, free tools:

* `formal/cone.py` walks back from every output of the eye through all logic, flip-flops and memories. With the two gates
  closed, no output has camera pixels, the engine, the eye's memory or the camera ring behind it. The engine is treated
  as a black box that may do anything. Six versions with a deliberate leak are all caught.
* `formal/gate.sv` proves for any pictures, maps and length of time: two scenes that differ only under covered cells give the
  same outputs, nothing comes out while the lamp is off, and people are uncovered only in a picture at whose start the
  wearer allowed it.

What this does not say:

* The detector misses people (it finds someone in 86.7 % of test photos with people), and what it misses is not covered.
* A photo is covered with the map of the picture before it. Fast head movement can outrun the margin of one cell.
* A hostile detector could use the 300 bits for something else, at most 300 per picture. The fingerprint of the loaded
  detector is readable and in every photo; checking it against a signature is up to the boot software.
* The switch must be a real one. If it were wired to a pin that software drives, software could uncover people.
* It is about the wiring in the source code. Somebody who opens the glasses can tap the camera's cable.

## Run

    make sim && make test PHOTOS=<folder with .jpg and labels.json>
    make prove

On the BOOM chip: `chip/data.py`, `chip/build.sh`, configuration `AuroraBoomEyeConfig`; sources go where those of the NPU2 go (`../README.md`).

## Not done

Signature over the hash (key, algorithm), the camera's real interface, a schedule that works strictly row by row (it would
need less memory), video, a smaller detector for a 130 or 180 nm test chip, layout, power from gate-level activity.
The camera must not deliver pixels faster than one in 24 clocks with a ring of 16 KB; at 20 the engine falls behind.
