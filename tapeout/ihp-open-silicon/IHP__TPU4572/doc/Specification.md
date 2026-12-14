# TPU4572 (Aurora-Nano-U) specification

## Purpose

A first-silicon test chip for the Aurora-Nano neural processor, an open accelerator for language-model
inference in smart glasses. It proves the matrix-vector engine, the INT8/INT4 weight formats and the
post-processing in silicon, at a size that fits an open MPW.

## Function

The host writes weights W (up to 32 rows × 64 columns INT8, or twice as many INT4 values) and an input
vector x over SPI, sets ROWS, CHUNKS, SHIFT and the mode bits, and writes START. The engine computes
y = W·x with 32-bit accumulators, 8 multiply-accumulates per clock, then applies a rounding right
shift by SHIFT, an optional ReLU and saturation to INT8. BUSY is high while it runs; DONE and the
`irq_done` pad go high at the end. The host reads the INT8 results, or the raw INT32 accumulators.

## Requirements

| Item | Requirement | Status |
| --- | --- | --- |
| Correctness | bit-exact against the Python golden model in `testbenches/gen_vectors.py` | RTL: 20 tests, 690 results, 2 seeds; routed gate-level: 3 tests, 98 results |
| Clock | 50 MHz at the slow corner (1.08 V, 125 °C) | met, 7.06 ns setup slack |
| Interface | SPI mode 0, system clock ≥ 8 × SPI clock | met in simulation |
| Area | fits a 2 × 2 mm padded die | 2.0 × 2.0 mm |
| Sign-off | IHP-Open-PDK DRC (required rules) and LVS clean | met |

## Silicon test

`release/v.1.0.0/doc/test-plan.md` gives the bring-up steps (supply currents, ID register, memory
read-back, the golden-model tests at 10, 25 and 50 MHz, INT4 and ReLU modes, shmoo over VDD).
`TPU4572-main/testbenches/host_test_pico.py` runs them from a Raspberry Pi Pico.
