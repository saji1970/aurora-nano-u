# Aurora G1 rev 1: architecture

Decided 24 December 2026: our own RISC-V chip built on open-source blocks, the
5G modem as a separate chip, and our own Linux-based OS instead of Android. The
model is the Raspberry Pi: one general-purpose Linux computer chip with a
screen, a camera, a card slot and serial ports.

This replaces the Android application cluster of the
[6 nm spec](../../docs/aurora-g1-soc-spec.md) as the thing being built. That
spec stays as the long-term target.

## What is ours and what is borrowed

| Block | Origin | Can we change it? |
| --- | --- | --- |
| CPU: CVA6, RV64GC, Sv39 MMU, 16 KB + 32 KB caches | open source, OpenHW Group, Solderpad 2.0 | yes, all of it; today only the configuration is ours (`rtl/g1r1_cva6_config_pkg.sv`) |
| AXI bridge, atomics, memory arbiter | ours | yes |
| HyperBus RAM controller, serial and parallel display port, image block (shrink, JPEG) | ours | yes |
| Camera capture, SPI (SD card, scanner), UART, PLIC, CLINT, audio, system control | ours | yes |
| AI engine: [NPU2](../../npu2), runs whole networks from RAM, 64 multipliers | ours | yes |
| Small NPU: Aurora-Nano | ours, same engine as the IHP test chip | yes |
| GPU | empty slot | Vortex (open) on FPGA later |
| 5G modem | separate certified module, bought | no, it is a sealed part |
| USB 1.1 host | open source, SpinalHDL (MIT); bus glue ours | yes |
| Built-in storage (eMMC) controller | ours | yes |
| Boot ROM, drivers for display, camera, storage and NPU, init, assistant, HUD | ours | yes |
| OpenSBI, Linux 6.12, BusyBox | open source | yes; Linux and BusyBox changes must be published (GPL-2.0) |

Why CVA6: 64-bit, runs standard Linux, plain SystemVerilog, a licence that
allows a commercial chip, and it has been made in silicon many times. The
closest case to ours is [Basilisk](https://arxiv.org/html/2505.10060v1) from ETH
Zurich: a CVA6 Linux SoC, fabricated at IHP in the same 130 nm process as our
Aurora-Nano-U, with open tools only. It measures 34 mm2 and runs at 62 MHz at
its nominal 1.2 V.

Why Linux and not a kernel of our own: Linux already has the file systems,
memory management, networking, USB, camera and serial frameworks. Everything the wearer sees and
every driver for our own blocks is ours.

## Block diagram

```
   +-------------------------- Aurora G1 rev 1 ---------------------------+
   |  CVA6 RV64GC + MMU + L1 caches                                       |
   |     | AXI4, 64 bit                                                   |
   |  AXI bridge: bursts, atomics, LR/SC                                  |
   |     |                         \                                      |
   |  memory arbiter                device bus, 32 bit                    |
   |   ^  ^  |                       |- boot ROM, CLINT, PLIC             |
   |   |  |  |                       |- UART0 console, UART1 modem        |
   |   |  |  |                       |- 2 x SPI, audio, GPIO, debug       |
   |   |  |  |                       |- small NPU, GPU slot               |
   |   |  '--|--- camera capture ----|                                    |
   |   |-----|--- display ports -----|                                    |
   |   '-----|--- image block -------|                                    |
   |         |--- USB host ----------|                                    |
   |         |--- eMMC host ---------|                                    |
   |         |--- NPU2 --------------'                                    |
   |     RAM controller                                                   |
   +---------|------------------------------------------------------------+
     2 RAM chips   eMMC   projector   camera   modem   SD slot   microphones, speaker
```

## Memory map

| Address | Block | PLIC interrupt |
| --- | --- | --- |
| `0x0000_0000` | debug module's own program, 4 KB, used while the CPU is stopped | |
| `0x0001_0000` | boot ROM, 8 KB, cached | |
| `0x0200_0000` | CLINT (timer, software interrupt) | |
| `0x0C00_0000` | PLIC, contexts: 0 machine, 1 supervisor | |
| `0x1000_0000` | UART0, console (16550A) | 1 |
| `0x1001_0000` | UART1, 5G modem (16550A) | 8 |
| `0x1010_0000` | system control | |
| `0x1011_0000` | GPIO, 32 pins with direction, interrupts and debounce (DesignWare register map) | 14 |
| `0x1020_0000` | audio | 3 |
| `0x1030_0000` | SPI, SD card (SiFive register map) | 5 |
| `0x1031_0000` | SPI, fingerprint or iris scanner (the same) | 15 |
| `0x1040_0000` | USB host (OHCI), 5G modem data | 9 |
| `0x1050_0000` | eMMC host, built-in storage | 10 |
| `0x1060_0000` | RAM controller status and delay settings | |
| `0x1070_0000` | SHA-256 and debug lock, for the boot ROM | |
| `0x4000_0000` | small NPU | 2 |
| `0x4100_0000` | GPU slot | 4 |
| `0x4300_0000` | parallel display port | 6 |
| `0x4301_0000` | camera capture | 7 |
| `0x4302_0000` | serial display port | 11 |
| `0x4303_0000` | image block | 12 |
| `0x4304_0000` | NPU2 | 13 |
| `0x8000_0000` | DRAM, cached | |
| `0xC000_0000` | the same DRAM, uncached, for DMA buffers | |

UART, PLIC, CLINT, SPI, GPIO and USB use register maps that Linux already knows, so the
stock drivers run them. Registers of our own blocks are described at the top of
each file in `rtl/`.

## Start-up

Aurora OS lives on built-in storage: an eMMC chip soldered to the board, as in a
phone. Nothing has to be plugged in or loaded.

1. At power-on the chip resets itself (`rtl/g1r1_reset.sv`) and the CPU starts in the boot ROM. It
   finds the best delays for the RAM bus, reads a header from sector 1 of the built-in storage, and
   checks that the header is signed with our key. Then it loads the start-up picture and puts it on
   the screen, then OpenSBI, Linux and the device tree. Every file must have the hash that the signed
   header gives; otherwise the chip does not start it. [secure-boot.md](secure-boot.md) has the details.
2. OpenSBI sets up machine mode and starts Linux. The display driver takes over
   the start-up picture, so the screen does not go dark.
3. Linux starts `/init` (`sw/os/init.c`), which mounts the data partition of the
   built-in storage on `/data`, keeps the assistant and the network script
   running, and handles power off.
4. The assistant (`sw/os/main.c`) holds a conversation with the wearer. It remembers what was said before ("send it",
   "tell her I'm late", "and the blue one"), asks for what is missing, and takes corrections. A small language model of our own
   ([lang/](../lang)) finds the action, or the kind of small talk, in free wording. It runs on the CPU, without a connection;
   exact commands are matched by keyword. Sending anything, deleting and powering off need a "yes" first.
   * Listening (`speech.c`, [speech/](../speech)) and speaking (`voice.c`) also run inside Aurora OS. **In the emulator only so far:**
     the chip has no driver for its microphone and speaker yet, and its CPU alone is too slow for them.
   * Apps of other makers take part in the same conversation: [app-conversation.md](app-conversation.md).

The SD slot stays for the first installation and for repair: if the built-in
storage holds no valid system, the boot ROM tries the card. GPIO_IN[1:0] can force the
card (1) or software already in DRAM (2), which must be signed too. An installer that copies the system
from the card to a new board's storage is not written yet.

The eMMC controller (`rtl/g1r1_emmc.sv`) and its Linux driver are ours. It uses
8 data lines at 25 MHz, 25 MB/s at most; the faster eMMC modes are not there.

## Buttons, sensors and debugging

- **Buttons and interrupt pins** hang on `rtl/g1r1_gpio.sv` and Linux's own drivers
  (`gpio-dwapb`, `gpio-keys`). In Aurora OS a button says a line, as if it was spoken: Enter
  takes a photo or answers "yes", Back answers "no", Home gives the status, Power asks
  whether to power off. The volume buttons reach Linux but do nothing yet.
- **I2C** for the camera and for touchpad, motion sensor and power chip is done in software
  on two pins each (`i2c-gpio`), about 100 kbit/s.
- **Modem port:** the UART stops sending by itself when the modem says so (CTS) and holds the
  modem back when its own buffer fills (RTS).
- **Debug port:** a standard RISC-V debug module
  ([riscv-dbg](https://github.com/pulp-platform/riscv-dbg)) behind JTAG. OpenOCD and GDB stop
  the CPU, read and write registers and memory, load programs and set breakpoints
  (`tools/openocd.cfg`). `make jtag-test` tries all that on the simulated chip.

## Clock

One 48 MHz clock from the board runs the chip and its USB port. There is no PLL.

## Memory

`rtl/g1r1_hyperram.sv` drives two Infineon S80KS5122 RAM chips (64 MB each) on
one 8-bit HyperBus. The bus runs at the chip clock with data on both edges:
96 MB/s at most, shared by everything on the chip. No PLL is
needed; two quarter-period delays shift the clock and the RAM's strobe. They are
simple cells in the design today and have to be set for the real process.

In simulation the chips are a model at the pins (`sim/g1r1_hyperram.h`) that
checks the main data sheet rules. The model is ours, not the maker's.
`HYPERRAM=0` gives a plain 64-bit port instead, for an FPGA board's own memory.

## Display ports

The chip has two display ports on the same pins. Software chooses one; after reset it is the
serial one.

**Serial, for displays that keep the picture themselves** (`rtl/g1r1_panel.sv`). It reads the
picture from RAM and sends it over one or four data lines, only when it has changed. What is
particular to a display is in registers, so software decides it, not the chip:

- the commands before and after the pixels, on one or four lines, with or without a
  data/command line,
- the SPI mode, clock, pauses, bit order and the order of the four lines,
- the pixels: 16 grey levels, 256 grey levels, 16-bit or 24-bit colour, in either order.

The first display is the green 640 x 480 micro-LED panel **JBD 0.13 inch** (JBD4010). Its
settings are in `sw/panel.h` for the boot ROM and in one table entry of the Linux driver
(`aurora_panel.c`) and follow its data sheet (JBD013VGA, version 2.0): line n carries bit n of a
pixel, four clocks after the last pixel, 1 us of rest after a command and 1 ms after "show", and at
power-on black at the four extreme positions, or the edge may stay lit. A full picture takes
12.8 ms on four lines at 24 MHz; one line works too, at about 20 pictures a second. The data sheet
gives the clock limit as "8 (32) MHz" without saying when which one counts, so a first test starts
slowly. The panel's signals are 2.5 V, see [package.md](package.md), "Signal voltage".
The boot ROM asks the display who it is and
sends the JBD commands only to a JBD; another display stays dark until Linux starts.
JBD is a Chinese company: it is for the proof of concept, the product is to avoid Chinese suppliers.

`make panel-test` runs the port with 3,000 random settings against a display that follows them.

**Parallel, for displays without a picture memory** (`rtl/g1r1_display.sv`): 16-bit colour,
HSYNC, VSYNC, DE and a 24 MHz pixel clock, for example 640 x 400 at 60 Hz. Such a display
wants every picture again and again, so it takes a third of what the RAM can give. Measured in
simulation (person detector on the AI engine, `sw/baremetal/npu2_test.c`):

| | one picture through the AI engine | |
| --- | --- | --- |
| no parallel display | 147 ms | |
| 640 x 400 at 60 Hz, 16-bit colour | 168 to 170 ms | 14 to 15 % slower: it fits |
| the same with 32 bits per pixel in RAM (24-bit colour) | 331 ms | less than half the speed: left out |

The display has the first turn at the RAM, so the others wait, not the picture. A display of
this kind usually also needs commands of its own (the SPI port below) and its own supplies.

## Scanner port

A second SPI port (`0x1031_0000`, the same block as for the SD card) is for a fingerprint or
iris scanner, up to 24 MHz, with GPIO28 as its interrupt and GPIO29 as its reset. Which scanner is not decided, so
there is no driver for one: Linux gives programs the port as `/dev/spidev1.0`. In simulation a
stand-in answers there (`scanner-check`). The pictures of a scanner are personal data. They
should be compared on the glasses and not be stored or sent.

## Image block

`rtl/g1r1_image.sv` shrinks a picture by 1, 2, 4 or 8 and writes it as RGB565 or
as JPEG. Compared with Pillow, the JPEG quality is the same to 0.1 dB
(`make image-test`). A 1920 x 1080 test picture took 76 ms at 50 MHz and went
from 4.1 MB to 121 KB. Aurora OS uses it for saved and sent photos through
`/dev/aurora-image`.

It takes RGB565. A sensor that gives raw data needs one more stage in front
(colour from the raw pattern, white balance, exposure), which is not written.

## Why one core

A second to sixth core would share the same 100 MB/s of RAM, and each one adds
about the size of the present core (8 mm2 with its caches) to a chip that already needs about 32 mm2 in
130 nm. The work on large pictures is done by the image block instead, and
recognition and stitching run on the command centre computer.

## Modem

The modem is a certified module next to the chip, with two connections.

- UART1 carries the standard AT commands: registration, signal, network time,
  texts, and opening the data link.
- USB carries mobile data. The chip has a USB 1.1 host (SpinalHDL's OHCI core,
  MIT licence, with our bus glue), run by the stock Linux driver. The modem shows
  up as a network adapter (CDC-ECM, a standard class; a module must offer it).
  12 Mbit/s is the limit of USB 1.1. We measured 8.7 Mbit/s of data towards the
  modem in simulation, 6.7 before the port got a read-ahead buffer.
- That is more than the LTE Cat 1 modem planned for the slim arms can upload
  (5 Mbit/s), so the modem is the limit, not USB. High-speed USB would need an
  outside PHY chip with 12 more pins, for which the routed board has no room, and
  a host controller we have not found as open source. It becomes worth it
  with a faster modem.

`report` and `send photo` post to a command centre over plain HTTP. There is **no
encryption and no login**, so this is a test of the link and nothing more.
In simulation the network behind the modem is libslirp, and the command centre is
`tools/command_centre.py` on the same computer. Calls are not done.

## Size, and the steps to hardware

Logic size from Yosys for a Xilinx 7-series FPGA (`make fpga-size`, synthesis
only, no place and route): about 109,000 LUTs, 61 DSP blocks and 25 block RAMs.
Most of it is the CPU core with its floating-point unit. The image block itself is about 2,200 LUTs without its DCT parts.
Yosys is usually larger than the vendor tool, so treat it as an upper estimate.

| Step | What it gives | Cost and state |
| --- | --- | --- |
| 1. Simulation | everything works, very slowly: one second on the chip takes about 10 to 15 minutes | free, **done** |
| 2. FPGA board | the same chip in real time, around 50 MHz, with a real screen, camera and modem | a board with at least 135,000 LUTs. The Arty A7-100T (63,400 LUTs) is too small. The Digilent Nexys Video (134,600 LUTs, HDMI, 512 MB DDR3) should fit, but tightly; Farnell UK lists it at GBP 535. The Genesys 2 (203,800 LUTs) has room, and upstream CVA6 already runs Linux on it. Still to do: DRAM controller for the board's memory, HDMI output, timing closure |
| 3. 130 nm test chip | our own silicon that boots Linux | [layout](layout.md) drawn with free tools, with pads and the AI engine NPU2, but four memories of the CPU are missing from it and it is being made again. The faulty one: 33.4 mm2, 13.3 million transistors, 74.5 MHz typical, 48.2 MHz slow (48 needed) and 0.13 W inside. At the EUR 1,000 to 1,500 per mm2 IHP quotes for open-source designs, roughly EUR 33,000 to 50,000 for 20 bare chips, before package and board. Pads and debug port are designed. Added to the design since then: power-on reset, adjustable RAM delay, secure boot and tests after manufacture. Still to do before an order: the projector port, a new layout with all of it, the signing key and IHP's answers. |
| 4. Product chip | phone-class speed, low power | a newer process and licensed memory, camera and display interfaces: millions, see the [6 nm spec](../../docs/aurora-g1-soc-spec.md) |

## What a real product still needs

| Missing | Why it matters | Way forward |
| --- | --- | --- |
| Speed | one simple core at tens of MHz (FPGA, 130 nm). A Raspberry Pi 4 has four faster cores at 1.5 GHz | more cores and a newer process, or keep the heavy work on the command-centre server |
| Faster memory | 100 MB/s limits everything on the chip, and more cores would not help | wider or faster RAM bus; LiteDRAM on FPGA; licensed LPDDR at newer nodes |
| Raw camera data | the likely sensors give raw data, not finished colour | a raw-to-colour stage in front of the image block |
| Live video | the image block makes single JPEG pictures, not a video stream | motion JPEG at a low rate first |
| Fast USB | only with a modem faster than LTE Cat 1 | USB 2.0 host with an external PHY chip |
| Several cameras, video decoding | the 360 degree view | stitch on the server, send one stream; hardware decoder is licensed IP |
| MIPI camera and display links | small sensors and micro-displays | bridge chips on the board first |
| GPU | 3D graphics | the HUD is drawn by the CPU; Vortex later |
| Encrypted storage, system updates (secure boot is done) | professional use, and a phone-like update that cannot brick the glasses | OpenTitan blocks; two copies of the system on the eMMC |
| Secure link to command and control, drones | the product goal; today only plain text messages and photos | TLS with a device certificate, then live video |
