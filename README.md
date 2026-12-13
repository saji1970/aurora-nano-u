# Aurora-Nano-U

A teaching-scale tapeout of the Aurora-Nano language-model accelerator for
**IHP SG13G2 (130 nm)**, the open process IHP fabricates for universities.
It runs the core operation of a small language model, a matrix-vector
multiply y = W·x with INT8 or INT4 weights, on a 2.0 × 2.0 mm die.

Design documents: [Aurora-1 GPU architecture](docs/aurora-1-architecture.md) (the full design this
comes from) and [Aurora-Nano for glasses](docs/aurora-nano-glasses.md) (the 2 × 2 mm language-model
chip this package scales down). The [glasses main board](docs/glasses-board.md) shows the
Android SoC, memory, displays, 5G and power around it, and the
[packaging plan](docs/glasses-packaging.md) shows how it fits in the frame. The [camera system](docs/glasses-camera.md)
adds a 12 MP camera with a hardware privacy LED, and the [Android OS and apps plan](docs/glasses-software-platform.md)
covers the software, app store and launch apps, and [Aurora OS](docs/aurora-os-architecture.md)
([code in `os/`](os/README.md)) builds it as an LLM-native Android: an on-device agent as the interface,
apps that publish capabilities, and a working app store. The [cost and sourcing estimate](docs/glasses-cost-and-sourcing.md)
covers development cost, unit cost, suppliers and manufacturers. The [funding requirement](docs/glasses-funding-requirement.md)
turns it into a staged investment ask. The [build package](docs/glasses-build-package.md) is the place to start building: a proof-of-concept parts list with costs and suppliers, pin-level connections, sizes, OS bring-up and a phased plan, with a [starter launcher app](apps/aurora-launcher/README.md). The [open-source chip options](docs/open-source-chip-options.md) survey open RISC-V, NPU and GPU designs and the cost and business case for a custom glasses chip.

## Aurora G1 SoC (the full glasses chip)

[`g1/`](g1/README.md) is the ground-up Aurora G1 SoC that is meant to replace the Qualcomm QCM8550: the
[6 nm architecture spec](g1/docs/aurora-g1-soc-spec.md) (own vs open vs licensed blocks, GPU plan, costs) and
revision 0, our own RISC-V core plus bus, peripherals and this NPU, which boots Linux 6.8 in simulation.

## What the chip does

A host (microcontroller or FPGA) loads weights and an activation vector over
SPI, starts the engine, and reads the results back.

| Item | Value |
| --- | --- |
| Process | IHP SG13G2, 130 nm, 1.2 V core, 3.3 V I/O |
| Die | 2.0 × 2.0 mm, 16 pads (8 signal, 8 power) |
| Clock | 50 MHz target |
| Engine | 8 multiply-accumulates per clock, 3-stage pipeline |
| Weights | 1 KB on chip: 1,024 INT8 or 2,048 INT4 weights |
| One run | up to 32 rows × 64 columns, 32-bit accumulators |
| Post-processing | rounding right shift, optional ReLU, saturation to INT8 |
| Host interface | SPI mode 0, system clock at least 8 × SPI clock |
| Logic area | 0.95 mm² of standard cells (about 38,700 cells) |

Memory map and SPI commands are documented at the top of
`rtl/aurora_nano_u.v`.

## Status

| Step | Status |
| --- | --- |
| RTL | done |
| RTL simulation vs Python golden model | pass: 20 tests, 690 results, 2 seeds |
| Bug-detection check (a ReLU bug planted on purpose) | caught: 48 errors |
| Full-chip simulation through IHP pad models | pass |
| Synthesis to IHP SG13G2 cells (Yosys) | done, 0.95 mm² |
| Gate-level simulation of the synthesized netlist | pass: 3 configurations, 80 results (1 × 8 INT8, 32 × 32 INT8, 7 × 24 INT4 with ReLU) |
| Logic timing estimate, slow corner (1.08 V, 125 °C) | 7.3 ns worst path, no wires, vs 20 ns clock |
| Place and route, GDSII | done: OpenROAD-flow-scripts, 0 routing and antenna violations, seal ring and metal fill |
| Sign-off timing, routed, 3 corners | 50 MHz met, fmax about 77 MHz, 0 setup or hold violations |
| DRC, LVS (IHP KLayout decks) | DRC clean on every required rule, density included; LVS match. Details in the [tape-out package](tapeout/README.md) |

The [tape-out package](tapeout/README.md) has the final GDSII, sign-off reports, a submission
folder for IHP's open MPW, and a second route for SCL Mohali 180 nm through India's ChipIN programme.

## Files

| Path | Contents |
| --- | --- |
| `rtl/an_spi_slave.v` | SPI slave, oversampled in the system clock domain |
| `rtl/an_mv_engine.v` | matrix-vector engine |
| `rtl/aurora_nano_u.v` | core: memories, registers, command decoder |
| `rtl/aurora_nano_u_chip.v` | chip top: core + IHP I/O pad ring |
| `tb/gen_vectors.py` | golden model and test vectors |
| `tb/tb_aurora_nano_u.v`, `tb/tb_chip.v` | testbenches (core, whole chip) |
| `syn/synth.ys`, `syn/timing.ys` | Yosys synthesis and timing-estimate scripts |
| `syn/aurora_nano_u_netlist.v` | synthesized gate-level netlist |
| `scripts/lib2models.py` | functional cell models for gate-level simulation |
| `scripts/glasses_board_diagram.py` | draws the glasses main-board block diagram |
| `scripts/glasses_packaging_diagram.py` | draws the glasses packaging plan |
| `flow/aurora_nano_u/` | OpenROAD-flow-scripts config: `config.mk`, SDC, power grid |
| `results/` | logs from the runs above |
| `docs/` | design documents and block diagrams |

## Reproduce the checks

```
git clone https://github.com/IHP-GmbH/IHP-Open-PDK ~/IHP-Open-PDK
make sim sim_chip synth gl IHP_PDK=~/IHP-Open-PDK
```

Needs `iverilog`, `yosys` and `python3`.

## Steps to tapeout

1. **Place and route.** Install OpenROAD-flow-scripts (its Docker image is the
   easiest route). Copy `flow/aurora_nano_u/` to
   `flow/designs/ihp-sg13g2/aurora_nano_u/` and `rtl/` into that folder, then from
   `flow/` run `make DESIGN_CONFIG=./designs/ihp-sg13g2/aurora_nano_u/config.mk`.
   Check `reports/` for setup and hold timing at the slow and fast corners.
2. **Seal ring.** Generate a 2000 × 2000 µm seal ring with the SG13G2 sealring
   PCell in KLayout, set `SEAL_GDS` in `config.mk`, and rerun the final step.
3. **Fill, DRC and LVS.** Run IHP's KLayout DRC deck (in the PDK under
   `ihp-sg13g2/libs.tech/klayout`) and LVS against the final netlist. Fix any
   violations in the flow, not by hand.
4. **Post-layout check.** Simulate the routed netlist with extracted delays
   (SDF) using the testbenches here.
5. **Submit.** Follow the submission rules of the shuttle you join: IHP's
   research and university MPW runs, or a programme your university uses.
   Confirm the allowed die size, pad and bond-pad rules and deadline first.

## Sizing it differently

The core is parameterised: `WAW` (weight words), `KW` (column chunks) and `RW`
(rows). Smaller values shrink the memories, which are most of the area. The
testbench assumes the default sizes.

## Bring-up on the bench

1. Power 1.2 V core and 3.3 V I/O, hold `rst_n` low, start a 50 MHz clock.
2. Release reset and read address `0x0F0F` over SPI: it must return `0xA5`.
3. Load weights, activations and registers, write `START`, wait for `irq_done`,
   read results. Compare against `tb/gen_vectors.py`.

## Licence

Apache-2.0 for the files in this package.
