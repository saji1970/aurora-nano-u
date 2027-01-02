# Glasses instructions for RISC-V: a trial

Would private instructions, added to RISC-V for the jobs of the glasses, be worth it in the next chip?
Three were designed, built and measured in simulation, 2 January 2027. The first chip (`../../rev1`) is not changed:
everything here works on a copy.

| Instruction | What it does in one go |
| --- | --- |
| `ag.blend` | lays text over 4 picture pixels, each with its own strength |
| `ag.diff` | adds up how much the brightness of 4 pixels changed since the last picture |
| `ag.dot8` | multiplies 8 pairs of 8-bit numbers and adds the results (language model) |

They use the opcode `custom-0`, which the RISC-V standard leaves to chip makers, so Linux and all normal programs keep working. They
keep nothing between two instructions, so Linux has nothing extra to save when it switches programs.
[`sw/glasses.h`](sw/glasses.h) has them for C, with a plain C version for other computers.

## Results

Clocks. "Plain" is the code as Aurora OS has it or the obvious C, "tuned" is the best we could do without new instructions.
**The fair comparison is with "tuned".**

**CVA6, the processor of the first chip, with the board's RAM chips at pin level**

| Job | Plain | Tuned | With our instruction | Gain over tuned |
| --- | --- | --- | --- | --- |
| Text over a 320 x 240 picture (8 % of the pixel groups touched) | 2,627,841 | 864,925 | 738,437 | 1.2x |
| The same with a see-through panel (39 % touched) | 3,714,468 | 1,389,201 | 742,996 | 1.9x |
| What moved, 320 x 240 | 3,803,023 | 1,303,132 | 871,497 | 1.5x |
| What moved, picture shrunk to 80 x 60 | 238,465 | 75,450 | 33,170 | 2.3x |
| Language model, 5 words (13.0 million in floating point, as in Aurora OS) | | 10,998,474 | 4,057,656 | 2.7x |
| Language model, 14 words (27.6 million in floating point) | | 23,415,113 | 9,548,195 | 2.5x |

**Medium BOOM, planned for the next chip, 512 KB second cache** (RAM like LPDDR; in brackets RAM like the first chip's)

| Job | Tuned | With our instruction | Gain |
| --- | --- | --- | --- |
| Text over a picture | 433,124 (356,762) | 371,462 (309,027) | 1.2x (1.2x) |
| See-through panel | 619,767 (574,057) | 352,116 (303,887) | 1.8x (1.9x) |
| What moved, 320 x 240 | 605,675 (537,741) | 292,608 (271,447) | 2.1x (2.0x) |
| What moved, 80 x 60 | 33,167 (32,632) | 25,171 (25,051) | 1.3x (1.3x) |
| Language model, 5 words (8.5 million in floating point) | 4,927,571 (4,497,406) | 2,838,694 (2,603,881) | 1.7x (1.7x) |

**What we have or can have without inventing anything**

| Job | Software | Alternative | Gain |
| --- | --- | --- | --- |
| Encrypt 8 KB (AES-128) on CVA6 | 742,536 | 29,894 with RISC-V's *standard* encryption instructions (Zkn), a switch in CVA6 | 25x |
| The multiplications of the language model, 5 words | 2,467,589 with `ag.dot8` | 273,301 in NPU2, the AI engine the first chip already has | 9x |

## What it means

* **The gain carries over to BOOM**, but it is modest: 1.2 to 2.1 times for pictures, 1.7 times for the language model. On CVA6 most of the
  remaining time of the picture jobs is waiting for the RAM, which no instruction shortens.
* **`ag.dot8` is the strongest of the three, and NPU2 does the same work 9 times faster still.** With NPU2 in the chip it is only worth having
  for small jobs, or when the engine is busy.
* **Movement does not need an instruction**: the first chip's image block shrinks the picture by itself, and then the tuned software needs 1.6 ms.
* **Encryption should use the standard instructions.** They are ready-made, and public code can use them. BOOM does not have them; they would have to be added.
* The language model with 8-bit numbers is a gain by itself, without new hardware: 16 % fewer clocks and a file of 2.0 instead of 3.3 MB.
  The multiplications in NPU2 would bring the 5-word sentence to about 1.9 million clocks (calculated: measured total, less the multiplications, plus
  NPU2's time; driver and the fitting of the scales not included), from 13.0 million today.

## Size

Logic synthesis for IHP 130 nm, before layout: 0.125 mm2 for all three (`ag.blend` alone 0.071, `ag.dot8` 0.045,
`ag.diff` 0.010). The whole processor, its
connection to them included, grows from 3.62 to 3.77 mm2 of logic (memories left out): 4 % more. RISC-V's standard encryption
instructions make it 3.72 mm2, 2.7 % more. (`../README.md` of the BOOM trial gives 4.8 mm2 for the same processor: its block
borders were kept in synthesis, here they were dissolved. Only the differences count.) The slowest path takes 4.5 ns in the slow corner, before wires; a clock
of the first chip lasts 20.8 ns.

## Are the results right?

* The unit alone: 2,625,008 random and extreme cases against the C version, 0 wrong (`make unit`).
* In the processor: pictures and movement are bit for bit those of the plain software; the tuned text is off by at most 1 step of 63.
* The language model with 8-bit numbers against the present one: the same action on all 376 sentences of ours, another one on 13 of 5,163
  sentences of CLINC150, with the same number right (4,729). The message differs in 46 of the 5,539.
* NPU2's results agree with the same arithmetic in C, in a sample of each layer. Its weights were made up; only sizes and time are the model's.
* AES gives the example of the standard (FIPS 197).

## What this does not show

* Battery: power was not measured. Fewer clocks usually mean less energy, but by how much is open.
* The chip was not laid out with the instructions, and Linux was not run on it. The jobs ran without an operating system, with the display and the camera off.
* BOOM's RAM is a simple model. The instructions sit at BOOM's ordinary port for additions (RoCC); deeper inside the processor they could be faster.
* The text arrives as a finished map of how much each pixel is covered, lined up with the picture. Aurora OS draws letter by letter today.

## Files and how to run

`rtl/g1x_ops.sv` is the arithmetic, the same file for both processors; `rtl/g1x_cvxif.sv` connects it to CVA6, `boom/` to BOOM.

```
make -C ../../rev1 sim        # once: CVA6, boot ROM
make unit chip                # the unit alone; rev 1's simulator with the instructions (tools/build_chip.sh)
make run-pic run-lm run-npu2  # the jobs; 15 to 60 minutes each
make quality CLINC=data_full.json                # 8-bit model against the present one
make area LIB_TYP=... LIB_SLOW=...               # pip: yowasp-yosys
```

BOOM: Chipyard 1.14.0 as in `../README.md` of branch `claude/project-thread-q84pju`, with its `slow-memory.patch`; copy `boom/AuroraGlasses.scala` to
`generators/chipyard/src/main/scala/example/`, `boom/AuroraConfigs.scala` to `config/` beside it and `rtl/g1x_ops.sv` to
`generators/chipyard/src/main/resources/vsrc/`. Then `sw/build.sh cy 1 cypic` and `tools/run_boom.sh build/cypic.elf pic 100 8 1`.
Traps: BOOM does not clear its floating-point rounding mode at reset (`sw/start.S` does it). When the submodule `radiance` is not fetched, take its
`chipyard.mk` away. `results/` has the raw output.
