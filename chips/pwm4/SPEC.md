# pwm4: SPI-controlled 4-channel PWM controller

Request (one line): "an SPI-controlled 4-channel PWM controller" — e.g. to dim the
glasses' LEDs or drive small motors from any microcontroller.

## Behaviour
Four 8-bit PWM outputs. Each period is 256 ticks; a tick is `PRESCALE + 1` system
clocks, so at 50 MHz the PWM frequency runs from 195 kHz (PRESCALE 0) down to
763 Hz (PRESCALE 255). Output `pwm[i]` is high for the first `DUTY[i]` ticks of a
period when channel i is enabled. New duty and enable values take effect at the next
period start (no glitches); PRESCALE takes effect at once.

## Pins (10 signal pads)
| Pin | Dir | Notes |
| --- | --- | --- |
| clk | in | 50 MHz system clock |
| rst_n | in, async | active-low reset, synchronised inside |
| spi_sck, spi_cs_n, spi_mosi | in, async | SPI mode 0, MSB first, oversampled: SCK <= clk / 8 |
| spi_miso | out | 0 when not selected |
| pwm[3:0] | out | registered outputs |

## SPI protocol
CS low, then a command byte `{R/W, addr[6:0]}` (R/W = 1 reads). While the command
byte shifts in, MISO returns the ID byte 0xA5. Then any number of data bytes:
a write stores each byte at addr, addr+1, ...; a read returns the registers at
addr, addr+1, ... on MISO (MOSI ignored). Unknown addresses read 0 and ignore writes.

## Registers
| Addr | Name | Reset | Bits |
| --- | --- | --- | --- |
| 0x00 | CTRL | 0x00 | [3:0] channel enable |
| 0x01 | PRESCALE | 0x00 | tick = PRESCALE + 1 clocks |
| 0x02-0x05 | DUTY0-3 | 0x00 | high ticks per 256-tick period |

Defaults picked: SPI (4 pins, universal), 8-bit duty, 1.0 mm die (10 pads fit, logic tiny).
