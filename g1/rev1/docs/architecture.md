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
| Display controller, camera capture, SD/SPI, UART, PLIC, CLINT, audio, system control | ours | yes |
| AI engine: Aurora-Nano NPU | ours, same engine as the IHP test chip | yes |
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
   |   |  |  |                       |- SPI (SD slot), audio, GPIO        |
   |   |  |  |                       |- NPU, GPU slot                     |
   |   |  '--|--- camera capture ----|                                    |
   |   '-----|--- display controller-|                                    |
   |         |--- USB host ----------|                                    |
   |         |--- eMMC host ---------'                                    |
   +---------|------------------------------------------------------------+
     DRAM   eMMC   screen   camera   5G modem   SD slot   microphones, speaker
```

## Memory map

| Address | Block | PLIC interrupt |
| --- | --- | --- |
| `0x0001_0000` | boot ROM, 8 KB | |
| `0x0200_0000` | CLINT (timer, software interrupt) | |
| `0x0C00_0000` | PLIC, contexts: 0 machine, 1 supervisor | |
| `0x1000_0000` | UART0, console (16550A) | 1 |
| `0x1001_0000` | UART1, 5G modem (16550A) | 8 |
| `0x1010_0000` | system control and GPIO | |
| `0x1020_0000` | audio | 3 |
| `0x1030_0000` | SPI, SD card (SiFive register map) | 5 |
| `0x1040_0000` | USB host (OHCI), 5G modem data | 9 |
| `0x1050_0000` | eMMC host, built-in storage | 10 |
| `0x4000_0000` | NPU | 2 |
| `0x4100_0000` | GPU slot | 4 |
| `0x4300_0000` | display controller | 6 |
| `0x4301_0000` | camera capture | 7 |
| `0x8000_0000` | DRAM, cached | |
| `0xC000_0000` | the same DRAM, uncached, for DMA buffers | |

UART, PLIC, CLINT, SPI and USB use register maps that Linux already knows, so the
stock drivers run them. Registers of our own blocks are described at the top of
each file in `rtl/`.

## Start-up

Aurora OS lives on built-in storage: an eMMC chip soldered to the board, as in a
phone. Nothing has to be plugged in or loaded.

1. At power-on the CPU starts in the boot ROM, which reads a boot table from
   sector 1 of the built-in storage. It loads the start-up picture first and puts
   it on the screen, then OpenSBI, Linux and the device tree. A sum over each file
   catches read errors; it is not a security check. Signed boot is not there yet.
2. OpenSBI sets up machine mode and starts Linux. The display driver takes over
   the start-up picture, so the screen does not go dark.
3. Linux starts `/init` (`sw/os/init.c`), which mounts the data partition of the
   built-in storage on `/data`, keeps the assistant and the network script
   running, and handles power off.
4. The assistant (`sw/os/main.c`) takes a line of plain words, picks a
   capability, and answers on the HUD. Sending anything and powering off need a
   "yes" first. It matches keywords; it does not contain a language model.

The SD slot stays for the first installation and for repair: if the built-in
storage holds no system, the boot ROM tries the card. GPIO_IN[1:0] can force the
card (1) or software already in DRAM (2). An installer that copies the system
from the card to a new board's storage is not written yet.

The eMMC controller (`rtl/g1r1_emmc.sv`) and its Linux driver are ours. It uses
8 data lines at 25 MHz, 25 MB/s at most; the faster eMMC modes are not there.

## 5G modem

The modem is a certified module next to the chip, with two connections.

- UART1 carries the standard AT commands: registration, signal, network time,
  texts, and opening the data link.
- USB carries mobile data. The chip has a USB 1.1 host (SpinalHDL's OHCI core,
  MIT licence, with our bus glue), run by the stock Linux driver. The modem shows
  up as a network adapter (CDC-ECM, a standard class; a module must offer it).
  12 Mbit/s is the limit of USB 1.1. That is enough for messages and
  pictures and for one compressed video stream, not for several.

`report` and `send photo` post to a command centre over plain HTTP. There is **no
encryption and no login**, so this is a test of the link and nothing more.
In simulation the network behind the modem is libslirp, and the command centre is
`tools/command_centre.py` on the same computer. Calls are not done.

## Size, and the steps to hardware

Logic size from Yosys for a Xilinx 7-series FPGA (`make fpga-size`, synthesis
only, no place and route): about 107,500 LUTs, 38 DSP blocks and 25 block RAMs.
Most of it is the CPU core with its floating-point unit. USB and built-in storage added about 5,500 LUTs.
Yosys is usually larger than the vendor tool, so treat it as an upper estimate.

| Step | What it gives | Cost and state |
| --- | --- | --- |
| 1. Simulation | everything works, very slowly: one second on the chip takes about 10 to 15 minutes | free, **done** |
| 2. FPGA board | the same chip in real time, around 50 MHz, with a real screen, camera and modem | a board with at least 135,000 LUTs. The Arty A7-100T (63,400 LUTs) is too small. The Digilent Nexys Video (134,600 LUTs, HDMI, 512 MB DDR3) should fit, but tightly; Farnell UK lists it at GBP 535. The Genesys 2 (203,800 LUTs) has room, and upstream CVA6 already runs Linux on it. Still to do: DRAM controller, HDMI output, timing closure |
| 3. 130 nm test chip | our own silicon that boots Linux | Basilisk needed 34 mm2. At the EUR 1,000 to 1,500 per mm2 IHP quotes for open-source designs, that is roughly EUR 34,000 to 51,000 for the run, before package and board. Needs HyperRAM instead of DDR |
| 4. Product chip | phone-class speed, low power | a newer process and licensed memory, camera and display interfaces: millions, see the [6 nm spec](../../docs/aurora-g1-soc-spec.md) |

## What a real product still needs

| Missing | Why it matters | Way forward |
| --- | --- | --- |
| Speed | one simple core at tens of MHz (FPGA, 130 nm). A Raspberry Pi 4 has four faster cores at 1.5 GHz | more cores and a newer process, or keep the heavy work on the command-centre server |
| DRAM interface | the chip has a memory port, not a DRAM controller | LiteDRAM on FPGA; HyperRAM on a 130 nm chip (as Basilisk does); licensed LPDDR at newer nodes |
| Fast USB | live video over 5G needs more than 12 Mbit/s | USB 2.0 host with an external PHY chip |
| Several cameras, video decoding | the 360 degree view | stitch on the server, send one stream; hardware decoder is licensed IP |
| MIPI camera and display links | small sensors and micro-displays | bridge chips on the board first |
| GPU | 3D graphics | the HUD is drawn by the CPU; Vortex later |
| Secure boot, encrypted storage, system updates | police use, and a phone-like update that cannot brick the glasses | OpenTitan blocks; two copies of the system on the eMMC |
| Secure link to command and control, drones | the product goal; today only plain text messages and photos | TLS with a device certificate, then live video |
