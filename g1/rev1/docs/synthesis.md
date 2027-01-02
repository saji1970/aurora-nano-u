# How our RISC-V chip is synthesised, step by step

Synthesis is step 1 of making the chip. It turns the design, which is text, into a list of real parts from
IHP's catalogue and of the wires between them. The free tool [Yosys](https://github.com/YosysHQ/yosys) does it. Our part is the design and
15 settings. The Yosys commands come from [OpenROAD-flow-scripts](https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts) ("the flow"), and our settings steer them.

## What goes in and what comes out

| | What | Where |
| --- | --- | --- |
| In | Our own Verilog | [`rtl/`](../rtl), [`../npu2/rtl`](../../npu2/rtl), [`../rtl`](../../rtl) |
| In | The CVA6 processor, at a fixed version | fetched by [`scripts/fetch_cva6.sh`](../scripts/fetch_cva6.sh) |
| In | The USB controller, at a fixed version | fetched by [`scripts/fetch_usb.sh`](../scripts/fetch_usb.sh) |
| In | Our settings | [`layout/config.mk`](../layout/config.mk), [`layout/chip.mk`](../layout/chip.mk) |
| In | IHP's parts catalogue | inside the flow's Docker image, and [IHP-Open-PDK](https://github.com/IHP-GmbH/IHP-Open-PDK) |
| Out | `1_2_yosys.v` | the list of parts and wires ("netlist") |
| Out | `synth_stat.txt` | how many of each part, and their area |
| Out | `1_synth.odb` | the same list in the format of the next step, with the factory test wires added |

## What happens when you type `layout/run.sh synth`

1. [`layout/run.sh`](../layout/run.sh) downloads IHP's kit if it is not there yet.
2. [`layout/files.sh`](../layout/files.sh) collects the list of Verilog files. It swaps the simulation's memories for IHP's blocks.
   [`layout/rtl.py`](../layout/rtl.py) writes the boot ROM's contents out as logic.
3. [`layout/keybit.py`](../layout/keybit.py) makes our one own part, which holds a bit of the signing key.
4. `run.sh` starts the Docker image `openroad/orfs` and calls `make synth` in it with our settings.
5. The flow runs Yosys twice. `synth_canonicalize.tcl` reads the design, `synth.tcl` does the real work.
6. `synth_odb.tcl` loads the result into OpenROAD and runs our [`layout/scan.tcl`](../layout/scan.tcl), which adds the factory test wires.

## Our settings

These are all the lines of `config.mk` and `chip.mk` that matter for synthesis. The rest is for the later steps.

| Setting | Value | What it does |
| --- | --- | --- |
| `PLATFORM` | `ihp-sg13g2` | Use IHP's 130 nm process and its catalogue |
| `DESIGN_NAME` | `g1r1_chip` | The top of the design, the whole chip with pads |
| `VERILOG_FILES` | our files | What to read |
| `SYNTH_HDL_FRONTEND` | `slang` | Read with slang, which understands the modern SystemVerilog of CVA6 |
| `SYNTH_SLANG_ARGS` | `-f cva6.f -D AURORA_IHP130 -D AURORA_IHP130_SRAM -D IHP_SRAM ...` | Also read CVA6's files, and switch our code to IHP's memory blocks |
| `VERILOG_TOP_PARAMS` | `BOOTROM_FILE ...` | Where the boot program is |
| `SYNTH_HIERARCHICAL` | `1` | Keep our blocks as separate boxes instead of melting everything together |
| `SYNTH_MEMORY_MAX_BITS` | `70000` | Stop with an error if a memory larger than this would be built from flip-flops |
| `INFER_CLKGATES` | `1` | Switch the clock off for flip-flops that keep their value. Cut the power by 65 % |
| `INFER_CLKGATES_MIN_NET_SIZE` | `8` | Only for groups of 8 or more |
| `POS_CLKGATE_AND_PORTS` | `sg13g2_lgcp_1 GATE:CLK:GCLK` | The catalogue part to use as that clock switch, and its pins |
| `DONT_USE_CELLS` | `sg13g2_IOPad*` | Never use a pad as an ordinary gate. Yosys once did, in the middle of the CPU |
| `SDC_FILE` | [`chip.sdc`](../layout/chip.sdc) | The clock: 48 MHz. OpenROAD uses it after Yosys; Yosys itself does not read it |
| `PRE_SYNTH_TCL` | [`scan.tcl`](../layout/scan.tcl) | Our script for the factory test wires |
| `LEC_CHECK` | `0` | Skip the flow's own comparison, which does not know the memory blocks. [`same.py`](../layout/same.py) does it instead |

IHP's part of the flow ([`platforms/ihp-sg13g2/config.mk`](https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts/blob/master/flow/platforms/ihp-sg13g2/config.mk)) adds the catalogue files and four more parts not to be used freely:
`sg13g2_lgcp_1`, `sg13g2_slgcp_1`, `sg13g2_sighold` and `sg13g2_dfrbp_2`.

## The parts catalogue

The catalogue is a text file, `sg13g2_stdcell_typ_1p20V_25C.lib`. For every part it gives the function, the area, and how fast it is
at 1.20 V and 25 C. One entry, shortened:

```
cell (sg13g2_nand2_1) {
  area : 7.2576;                  (in square micrometres)
  pin (Y) { function : "!(A*B)"; }
```

A name reads like this: `sg13g2` is the process, `nand2` is a NAND gate with 2 inputs, `_1` is the strength.

### Gates and flip-flops in our chip

Counted in the netlist of the layout now being made, as it enters the floor plan (1 January 2027): **722,198 parts** of 57 kinds.

| Part | Number | What it is |
| --- | --- | --- |
| `buf` | 207,435 | Repeats a signal with more strength |
| `sdfrbpq` | 71,679 | Flip-flop, keeps one bit, with an extra input for the factory test |
| `dfrbpq` | 707 | The same without the test input |
| `nand2`, `nand3`, `nand4` | 81,587 | NOT (A AND B ...) |
| `nor2`, `nor3`, `nor4` | 69,799 | NOT (A OR B ...) |
| `xor2`, `xnor2` | 55,652 | Different? / equal? The heart of adders |
| `o21ai` | 45,714 | NOT ((A OR B) AND C) in one part |
| `a21oi`, `a22oi`, `a221oi` | 69,723 | NOT ((A AND B) OR ...) in one part |
| `mux2`, `mux4` | 36,241 | Selects one of 2 or 4 inputs |
| `inv` | 16,820 | NOT |
| `slgcp` | 1,418 | Clock switch with a test input |
| others | 65,423 | AND, OR, mixed gates, delays, fixed 0 and 1 |

**Why the chip's checks say about 500,000.** `same.py` compares 500,895 parts of the same netlist. It looks through parts that only pass a
signal on, because later steps add and remove those freely:

| | |
| --- | --- |
| All small parts | 722,198 |
| without buffers, inverters and delay cells | - 224,338 |
| without the parts for a fixed 0 or 1 | - 298 |
| with memory blocks, key bits and signal pads (41 + 3,073 + 128) | + 3,242 |
| with the chip's 91 output and two-way pins | + 91 |
| Compared by `same.py` | 500,895 |

Yosys itself chooses `dfrbpq` and `lgcp`. `scan.tcl` exchanges most of them for the versions with a test input, `sdfrbpq` and `slgcp`, right after.

### Memory blocks

Yosys does not choose these. We name them in the Verilog, and [`layout/ihp130_cells.v`](../layout/ihp130_cells.v) tells Yosys
only which pins they have. They stay closed boxes. The chip has 41 of them, 139 KB together.

| IHP block | Number | Used for |
| --- | --- | --- |
| `RM_IHPSG13_1P_512x64` | 12 | Data of the CPU's caches |
| `RM_IHPSG13_1P_256x48` | 12 | Address tags of the CPU's caches |
| `RM_IHPSG13_1P_2048x64` | 4 | Picture memory of the AI engine NPU2 |
| `RM_IHPSG13_1P_64x64` | 8 | Weights of NPU2 |
| `RM_IHPSG13_1P_256x64` | 1 | Weights of the first AI engine |
| `RM_IHPSG13_2P_512x32` | 1 | USB packet buffer |
| `RM_IHPSG13_2P_512x8`, `256x8`, `256x16` | 3 | Buffers of the image block |

`512x64` means 512 rows of 64 bits. `1P` has one door, `2P` has two, so it can be read and written at once. Each name ends in `_c2_bm_bist`.

### Pads and our own part

The chip has 176 pads from IHP's pad library (`sg13g2_IOPad...`), chosen by us in [`rtl/g1r1_chip.sv`](../rtl/g1r1_chip.sv).
`aurora_keybit`, one bit of the signing key, is there 3,073 times.

## The Yosys commands

This is what the flow's scripts run for our chip, with our settings filled in and in the right order. Paths are shortened: `$LIB` is the catalogue
file and `$PADS` the pad library. The flow writes them as Tcl, where a few names differ (`renames` is `rename` here).

### Part 1: read the design (`synth_canonicalize.tcl`)

```
read_liberty -overwrite -setattr liberty_cell -lib $LIB $PADS
read_liberty -overwrite -setattr liberty_cell -unit_delay -wb -ignore_miss_func -ignore_buses $LIB $PADS
read_slang -D SYNTHESIS --keep-hierarchy --compat=vcs --ignore-assertions --top g1r1_chip
           (our Verilog files) cells_clkgate.v -G BOOTROM_FILE="build/bootrom.hex"
           --blackboxed-module (once for every part in $LIB and $PADS)
           -f build/layout/cva6.f -D AURORA_IHP130 -D AURORA_IHP130_SRAM -D IHP_SRAM
           --allow-use-before-declare --ignore-initial
setattr -unset init
hierarchy -check -top g1r1_chip
opt_clean -purge
write_rtlil 1_1_yosys_canonicalize.rtlil
```

| Command | In plain words |
| --- | --- |
| `read_liberty` | Learn the names, areas and functions of IHP's parts |
| `read_slang` | Read all Verilog and understand it. Registers and "+" signs become boxes called `$dff` and `$add` |
| `setattr -unset init` | Forget starting values. A real flip-flop wakes up at random |
| `hierarchy -check` | Is every block that is used also there? |
| `opt_clean -purge` | Throw away what nothing uses |
| `write_rtlil` | Save, in Yosys's own format |

### Part 2: simplify, still in whole numbers (`synth.tcl`)

```
read_rtlil 1_1_yosys_canonicalize.rtlil
hierarchy -check -top g1r1_chip
scratchpad -set flatten.separator .
synth -run :fine
cellmatch -derive_luts =A:liberty_cell
keep_hierarchy -min_cost 0
synth -flatten -run coarse:fine -extra-map lcu_kogge_stone.v
tribuf -logic
opt_clean
memory_collect
```

| Command | In plain words |
| --- | --- |
| `synth -run :fine` | A bundle of about 15 commands. The main ones are below |
| `keep_hierarchy -min_cost 0` | Mark every block to stay a box of its own (`SYNTH_HIERARCHICAL`) |
| `synth -flatten ... -extra-map` | The same bundle once more. `-extra-map` picks a fast way of building adders, called Kogge-Stone |
| `tribuf -logic` | Replace wires shared by several drivers with ordinary selection logic |
| `memory_collect` | List all memories. The flow now stops if one is over our limit of 70,000 bits |

Inside the `synth` bundle:

| Command | In plain words |
| --- | --- |
| `proc` | Turn every `always` block into registers and selectors |
| `opt` | Simplify: compute what is fixed, join what is doubled, drop what is unused |
| `fsm` | Find state machines and store their states better |
| `wreduce` | Make numbers only as wide as they need to be |
| `peepopt` | Small known tricks |
| `alumacc` | Turn + and - into adder boxes (`$alu`) |
| `share` | Let two operations that never happen together use one adder |
| `memory -nomap` | Tidy up the memories |

### Part 3: break it into single bits

```
synth -top g1r1_chip -run fine: -noabc -extra-map lcu_kogge_stone.v
chformal -remove
delete t:$print
rename -wire
opt -purge
```

| Command | In plain words |
| --- | --- |
| `synth -run fine:` | `memory_map` builds small memories from flip-flops, `techmap` builds everything else from AND, OR, NOT, XOR |
| `chformal -remove`, `delete t:$print` | Remove checks and messages that only make sense in a simulation |
| `rename -wire` | Name each flip-flop after its register in our Verilog, so that we can find it again |

### Part 4: swap in IHP's parts

```
dfflegalize -cell $_DLATCH_P_ x -cell $_DLATCH_N_ x t:$_DLATCH_*
techmap -map cells_latch.v
clockgate -pos sg13g2_lgcp_1 GATE:CLK:GCLK -min_net_size 8
dfflibmap -liberty $LIB -liberty $PADS -dont_use (the five names)
opt
setundef -zero
abc -script abc_speed.script -liberty $LIB -liberty $PADS -dont_use (the five names) -constr abc.constr
```

| Command | In plain words |
| --- | --- |
| `dfflegalize`, `techmap` | Latches become IHP's latches |
| `clockgate` | Put in the clock switches |
| `dfflibmap` | Every flip-flop becomes an IHP flip-flop |
| `setundef -zero` | Where the design leaves a value open, take 0 |
| `abc` | The big one. It tries many ways to build the remaining logic from IHP's gates and keeps the fast ones |

The five names after `-dont_use` are `sg13g2_IOPad*` and IHP's four from above. `abc.constr` has two lines, which tell `abc` how strong the gate
before is and how much load comes after: `set_driving_cell sg13g2_buf_4` and `set_load 6.0`.

`abc_speed.script` has its own small commands. It repeats four of them five times: `&syn2` (rewrite the logic), `&if -g -K 6`
(regroup it), `&synch2` (collect alternatives), `&nf` (choose gates). At the end `buffer -c`, `upsize -c` and `dnsize -c` add buffers and
pick the strength of each gate.

### Part 5: clean up, check and write

```
splitnets
opt_clean -purge
hilomap -singleton -hicell sg13g2_tiehi L_HI -locell sg13g2_tielo L_LO
insbuf -buf sg13g2_buf_1 A X
tee -o synth_check.txt check
tee -o synth_stat.txt stat -hierarchy -liberty $LIB -liberty $PADS
check -assert -mapped
write_verilog -nohex -nodec 1_2_yosys.v
```

| Command | In plain words |
| --- | --- |
| `splitnets` | Bundles of wires become single wires |
| `hilomap` | A fixed 1 or 0 comes from IHP's parts for that |
| `insbuf` | A wire that only passes through a block gets a buffer |
| `check`, `stat` | Look for mistakes, count the parts |
| `check -assert -mapped` | Stop if anything is left that is not a catalogue part |
| `write_verilog` | Write the finished list |

## Watch one small block go through

[`layout/synth_demo.sh`](../layout/synth_demo.sh) does all this for one block, the power-on reset
([`rtl/g1r1_reset.sv`](../rtl/g1r1_reset.sv)), in seconds. It needs only Docker:

```
cd g1/rev1
layout/synth_demo.sh
```

What happens to its line `wire [BITS-1:0] next = n + 1'b1;` and the registers around it:

| After | The adder is | The registers are | Boxes in the block |
| --- | --- | --- | --- |
| Reading | 1 `$add` | 7, together 55 bits | 24 |
| Simplifying | 1 `$alu` | 7 | 24 |
| Single bits | part of the 132 AND, OR, NOT, XOR | 39 of one bit each | 171 |
| IHP's parts | part of about 115 gates | 39 `sg13g2_dfrbpq_1` | 154 |

The finished list has lines like this, one bit of the counter:

```
sg13g2_dfrbpq_1 \n[1]$_SDFFE_PP0P_  (
  .CLK(clk),
  .D(_014_),
  .Q(\n[1] ),
  .RESET_B(_113_)
);
```

Read it as: a flip-flop, its clock pin joined to `clk`, its input to wire 14, its output to `n[1]`.

### Why 39 flip-flops and not 55

The block keeps its counter three times in different codes, so that random values at power-on do not look like a real count.
Yosys noticed that every bit of the third copy always equals a bit of the first two, and joined them. The chip's current netlist has the same 39.

The protection is weaker than the comment in the file says: the chance that random values agree is 1 in 65,536, not one in four thousand million.
If that happened, the reset would in nearly all cases be too short rather than missing. The cure is to put each copy in a small module of its own marked
`(* keep_hierarchy *)`, which gives all 55 in a trial; `(* keep *)` on the registers is not enough. The cure is on the list for the next synthesis; the layout being made now keeps the 39.

This is a good lesson about synthesis: it keeps what the circuit does, and removes what looks doubled, also when it was doubled on purpose.

## Run it for the whole chip

```
cd g1/rev1
layout/run.sh synth        # 27 minutes last time, 2.2 GB of memory
layout/gatesim.sh          # self test on the finished gates
```

The results are in `/work/orfs/out`: `results/.../1_2_yosys.v`, `reports/.../synth_stat.txt` and `logs/.../1_2_yosys.log`.

## Versions, and how this was checked

- The chip was synthesised on 31 December 2026 with the `openroad/orfs` image of 24 December 2026
  (`sha256:6645276c1ef2...`), Yosys 0.68.
- The commands were read from the scripts in the image of 1 January 2027, also Yosys 0.68, with our settings put in by the flow itself. Their order was
  checked against the log of the chip's own run.
- The numbers of parts were counted in the chip's own netlist, after `scan.tcl`. Flip-flops, clock switches and memory blocks agree with the log.
- CVA6 is fixed at commit `bc70d82`, the USB controller at `17c1d3d`. The Docker image and IHP's kit are not fixed to a version. They should be before a chip is ordered.
