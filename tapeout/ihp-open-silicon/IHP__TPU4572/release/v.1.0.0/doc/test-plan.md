# Aurora-Nano-U silicon test plan

This plan applies to both tape-out routes: the IHP SG13G2 chip (2.0 × 2.0 mm) and the SCL 180 nm chip
(3.0 × 3.0 mm). Both use the same 8 signal pads, SPI protocol and memory map. Only the supply voltages
differ.

| | IHP SG13G2 | SCL 180 nm |
| --- | --- | --- |
| Core supply VDD | 1.2 V (1.08 to 1.32 V) | 1.8 V (1.62 to 1.98 V), check SCL datasheet |
| Pad supply IOVDD | 3.3 V | 3.3 V |
| System clock, design target | 50 MHz | 40 MHz |
| Package | QFN-24 from IHP, or bare die on a test PCB | QFN-16, 7 × 7 mm, chip-on-board from SCL |

## 1. Equipment

* Bench supply, two channels with current readout (VDD and IOVDD), current limit set to 50 mA each.
* Raspberry Pi Pico (or any 3.3 V microcontroller or FPGA) as the SPI host and clock source.
* Signal generator able to give a 3.3 V square wave up to 50 MHz, for the clock sweep (step 6).
* Oscilloscope or logic analyser, 4 channels or more.
* Test PCB or socket for the package. A two-layer board with the chip, 100 nF + 1 µF decoupling on
  each supply pin, a 0.1-inch header for the Pico and SMA input for the clock is enough.
* Optional: temperature chamber or hot plate for step 7.

Host script: [`host_test_pico.py`](host_test_pico.py). It uses the same golden model as the RTL
testbench (`tb/gen_vectors.py`), so a passing chip gives bit-exact results.

## 2. Wiring

| Chip pad | Direction | Pico pin | Notes |
| --- | --- | --- | --- |
| clk | in | GP9 (PWM) or signal generator | system clock, must be ≥ 8 × SPI clock |
| rst_n | in | GP6 | active low, asynchronous; hold low for at least 2 clock cycles with the clock running |
| spi_sck | in | GP2 | SPI mode 0 |
| spi_cs_n | in | GP5 | active low |
| spi_mosi | in | GP3 | |
| spi_miso | out | GP4 | always driven (no tri-state), so it cannot share a bus with other SPI devices |
| irq_done | out | GP7 | high when a run finishes, cleared by the next START |
| busy | out | GP8 | high while the engine runs |
| VDD, VSS | supply | bench supply 1 | core |
| IOVDD, IOVSS | supply | bench supply 2 | 3.3 V pads, VSS and IOVSS tied on the PCB |

Pad positions and package pins are in each route's `pinout.md`.

## 3. Test steps

Run the steps in order. Stop at the first failure and use the debug notes.

| # | Step | Pass criteria | If it fails |
| --- | --- | --- | --- |
| 1 | Visual check under a microscope: bond wires, no cracks, die ID visible | all 16 bonds present | return to packager |
| 2 | Supply power-up with clock stopped and rst_n low. Ramp IOVDD to 3.3 V, then VDD | static current IOVDD < 1 mA, VDD < 2 mA (leakage, 38,700 cells) | > 10 mA means a short: check package orientation, then measure pin to pin with the supplies off |
| 3 | Start the 10 MHz clock, release rst_n, read the ID register (address 0x0F0F) | reads 0xA5 | probe spi_miso; if it never toggles, check clk and spi_cs_n reach the die; try a slower SPI clock (100 kHz) |
| 4 | Memory test: write and read back 0x00, 0xFF, 0x55, 0xAA through all 1 KB of weights and 64 bytes of activations | no mismatch | note failing addresses; a stuck bit in one byte lane points at one flip-flop column |
| 5 | Functional test: `host_test_pico.py`, 50 random tests across INT8 and INT4, ReLU on and off, 1 to 32 rows, 8 to 64 columns, shifts 0 to 15 | 0 row errors; busy high during each run, irq_done rises at the end | compare the raw INT32 accumulators first: a wrong accumulator points at the MAC array, a right accumulator with a wrong INT8 result points at shift, ReLU or saturation |
| 6 | Clock sweep: repeat step 5 at 10, 20, 30, 40, 50, 60, 70 MHz with SPI at clock / 10 | passes at the design target (50 MHz IHP, 40 MHz SCL) | record the highest passing clock per chip |
| 7 | Voltage and temperature corners: step 6 at VDD −10 % and +10 %, at 25 °C and 85 °C | passes at the design target at all corners | plot max clock against VDD |
| 8 | Power: measure VDD current during back-to-back runs at 50 MHz (32 rows × 64 columns) and idle | record mW, compute energy per multiply-accumulate | compare with the 1.2 V estimate from the place-and-route report |
| 9 | Repeat steps 2 to 5 on every die received | yield = passing dies / dies tested | |

## 4. Throughput check

One run of 32 rows × 64 columns is 2,048 multiply-accumulates. The engine does 8 per clock, so it takes
256 clocks plus about 5 clocks of pipeline, about 5.2 µs at 50 MHz. Measure the time from the START write
to the rising edge of irq_done on the scope; it should be within 10 % of 261 clocks.

## 5. Record keeping

For every die keep: die number, package, supply currents at step 2, ID read, memory test result, error
count at each clock and corner, and max clock. The host script prints one line per test, so saving the
serial log per die is enough.
