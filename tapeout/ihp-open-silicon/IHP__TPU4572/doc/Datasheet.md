# TPU4572 (Aurora-Nano-U) datasheet

| Parameter | Value |
| --- | --- |
| Technology | IHP SG13G2, digital only (standard cells, `sg13g2_io` pads, `bondpad_70x70`) |
| Die | 2.0 × 2.0 mm including seal ring (1999.6 µm), top cell `TPU4572` |
| Pads | 16: 8 signal, 4 core supply, 4 I/O supply; 70 × 70 µm bond pads, 4 per side |
| Supplies | VDD 1.2 V core, IOVDD 3.3 V I/O; VSS and IOVSS tied together on the board |
| Clock | 50 MHz target; static timing met at slow (1.08 V, 125 °C), typical and fast (1.32 V, −40 °C) corners; fmax about 77 MHz |
| Power | about 3 mW at 50 MHz, 1.2 V (OpenROAD estimate, default switching activity) |
| Engine | 8 multiply-accumulates per clock, 3-stage pipeline, 32-bit accumulators |
| Weights | 1 KB on chip: 1,024 INT8 or 2,048 INT4 |
| Activations / results | 64 × INT8 input vector, 32 results (INT8 after shift/ReLU/saturation, and raw INT32) |
| Host interface | SPI mode 0; system clock at least 8 × SPI clock |
| Outputs | `sg13g2_IOPadOut4mA`, about 7 ns edges into 5 pF |
| Cells | 58,424 standard cells (10,335 flip-flops); 70 % placement utilisation in a 1.30 × 1.30 mm core |

## Pins

| Signal | Direction | Description |
| --- | --- | --- |
| clk | in | system clock, 50 MHz |
| rst_n | in | asynchronous reset, active low |
| spi_sck, spi_cs_n, spi_mosi | in | SPI mode 0 |
| spi_miso | out | SPI data out |
| busy | out | high while a job runs |
| irq_done | out | high when a job has finished, until the host clears it |
| VDD / VSS | supply | 1.2 V core (2 pairs) |
| IOVDD / IOVSS | supply | 3.3 V pad ring (2 pairs) |

Pad positions and the QFN-24 bonding table: `release/v.1.0.0/doc/pinout.md`.

## SPI commands

* `0x02 ADDR_H ADDR_L DATA...`: write, address auto-increments
* `0x0B ADDR_H ADDR_L DUMMY DATA...`: read, address auto-increments

## Memory map

| Address | Contents |
| --- | --- |
| 0x0000-0x03FF | weights, 1 KB |
| 0x0800-0x083F | activation vector x, 64 × INT8 |
| 0x0C00-0x0C1F | results, 32 × INT8 |
| 0x0D00-0x0D7F | results, 32 × INT32 accumulators, little endian |
| 0x0F00 | CTRL: bit0 START, bit1 INT4 weights, bit2 ReLU |
| 0x0F01 | ROWS 1..32 |
| 0x0F02 | CHUNKS (columns / 8) 1..8 |
| 0x0F03 | SHIFT 0..31 |
| 0x0F04 | STATUS: bit0 BUSY, bit1 DONE (read only) |
| 0x0F05 | WBASE, first weight word 0..127 |
| 0x0F0F | ID = 0xA5 (read only) |
