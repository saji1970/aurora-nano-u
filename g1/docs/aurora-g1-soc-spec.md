# Aurora G1 SoC: architecture specification

The Aurora G1 is a glasses SoC designed without any Qualcomm design. It is meant to
replace the Qualcomm QCM8550 on the Aurora main board. It runs Android (RISC-V),
drives the HUD and cameras, and runs on-device AI on the Aurora-Nano NPU.

The rest of the glasses platform (5G, Wi-Fi/Bluetooth, GNSS, power, audio and every other function the
Qualcomm chips provide) is covered in [aurora-g1-platform.md](aurora-g1-platform.md).

This document has three parts:

1. **The target chip**: a 6 nm-class SoC, its blocks, and for each block whether it is
   our own RTL, open-source RTL, or IP that has to be licensed.
2. **Revision 0, which runs today**: the part of the G1 written from scratch in this repository. It
   boots Linux 6.8 in simulation and drives the NPU from Linux user space.
3. **How to get from revision 0 to 6 nm silicon**: the stages, costs and timeline.

Status words used below: **runs** (in this repository, tested in simulation),
**written** (RTL or files exist but are not tested on hardware), **planned** (not started).

---

## 1. The target: Aurora G1 at 6 nm

### 1.1 What it has to match

| | Qualcomm QCM8550 (today's board) | Aurora G1 target |
| --- | --- | --- |
| CPU | 1+4+3 Kryo (Arm), up to 3.2 GHz | 2 big + 4 little RISC-V RV64 (RVA23 profile), 2.0 to 2.5 GHz big |
| GPU | Adreno 740 | licensed mobile GPU in silicon; Vortex (open) for the FPGA proof |
| AI | Hexagon NPU, ~48 TOPS (vendor figure) | Aurora-Nano NPU array, 16 TOPS INT8 / 32 TOPS INT4 (glasses-sized) |
| Memory | LPDDR5X, 16 GB PoP | LPDDR5X-8533, 64-bit, 16 GB PoP |
| Camera | Spectra ISP, 3 ISPs | 2 camera inputs (12 MP main + tracking), one licensed ISP |
| Video | 8K encode | 4K30 encode / decode (licensed codec) |
| Display | DSI, DP | 2 × MIPI DSI (one per eye HUD) |
| Radios | Wi-Fi 7 / 5G modem outside or in companion chips | Wi-Fi/BT and LTE/5G as separate chips (same as the QCM8550 board) |
| Process | TSMC 4 nm | TSMC N6 (6 nm), 25 to 35 mm² |

The G1 is deliberately smaller than the QCM8550: glasses have a 1 to 2 W budget, a small
battery and a HUD instead of a phone screen. The comparison is about what the glasses
need, not about matching a phone chip block for block.

### 1.2 Block diagram

```
                 +---------------------------------------------------------------+
                 |                       Aurora G1 (N6)                          |
  LPDDR5X  <---->| LPDDR5X PHY [L] -- memory controller [O/R]                    |
  16 GB PoP      |                          |                                    |
                 |   +----------------------+----------------------------------+ |
                 |   |        coherent AXI / CHI-style network-on-chip [O]     | |
                 |   +--+--------+--------+--------+--------+--------+-------+-+ |
                 |      |        |        |        |        |        |       |   |
                 |  big cluster little   GPU      NPU      ISP     video   system|
                 |  2x RV64     4x RV64  [L]/[V]  Aurora   [L]     codec   island|
                 |  XiangShan   CVA6     IMG/NEMA Nano x16          [L]    (rev 0)|
                 |  class [V]   [V]      Vortex   [O]                      R1 core|
                 |  + L2/L3 [O]                                            [O]   |
                 |      |                                                   |    |
                 |  OpenTitan root of trust [V]     PLIC/AIA [O]  CLINT [O]  |    |
                 |                                                          |    |
                 |  MIPI CSI-2 x2 ctrl [O] + D/C-PHY [L]   MIPI DSI x2 ctrl [O]   |
                 |  + D-PHY [L]   USB 3.2 ctrl+PHY [L]   SPI/I2C/I3C/UART/GPIO [O]|
                 |  PLLs, PVT sensors, eFuse, I/O pads [F]                       |
                 +---------------------------------------------------------------+
     [O] our own RTL (Aurora)   [V] open-source RTL we integrate   [L] licensed IP
     [F] foundry or foundation IP (comes with the process / IP partner)
```

### 1.3 Block list: own, open or licensed

| Block | What it is | Source | Why | Status here |
| --- | --- | --- | --- | --- |
| R1 system core | RV32IMA, M+U mode, boot/always-on core | **own** (`rtl/core`) | small, written from scratch | **runs**: boots Linux |
| Little cores | 4 × RV64GC(V), in-order, Linux/Android capable | **open**: CVA6 (OpenHW, Solderpad) | silicon-proven at 22 nm, MMU (Sv39), runs Linux | planned (rev 1) |
| Big cores | 2 × out-of-order RV64 RVA23 | **open**: XiangShan (Kunminghu, Mulan PSL v2) | open high-performance core with vector, aimed at RVA23 | planned (rev 2) |
| Caches and coherence | L1 in cores, shared L2/L3, coherent NoC | **own + open** (OpenPiton/PULP AXI building blocks) | | planned |
| Interconnect | AXI4 NoC; rev 0 uses a simple single-master bus | **own** (`rtl/bus`) | | **runs** (rev 0 bus) |
| Interrupts | CLINT, PLIC (later AIA for Android) | **own** | standard RISC-V register maps | CLINT and PLIC **run** |
| Audio front end | I2S out to the codec, PDM microphones with CIC filter | **own** (`rtl/periph/g1_audio.v`) | digital audio stays inside the G1 | **runs** |
| NPU | Aurora-Nano engines scaled to 16 TOPS | **own** (`../rtl/an_mv_engine.v`) | our AI differentiator | 1 engine **runs** on the G1 bus |
| GPU | mobile GPU with Android Vulkan + GLES drivers | **licensed** for silicon, **open** Vortex for FPGA | see section 1.4 | slot **runs** (no GPU core yet) |
| Memory controller | LPDDR5X front end (scheduling, refresh, ECC) | **own** or licensed | controllers can be written; PHY cannot | rev 0 port **runs** against a model |
| LPDDR5X PHY | 8.5 Gb/s analog I/O, training | **licensed** (Synopsys, Cadence, or the design partner's) | analog, process-specific | — |
| MIPI CSI-2 / DSI controllers | camera in, HUD out | **own** or open | digital packet logic | planned |
| MIPI D-PHY / C-PHY | high-speed analog lanes | **licensed** | analog, process-specific | — |
| ISP | demosaic, HDR, noise, 3A | **licensed** (VeriSilicon, Arm-class vendors) | years of image tuning | — |
| Video codec | H.264/H.265/AV1 4K30 | **licensed** (Chips&Media, Allegro DVT, VeriSilicon class) | standards and patent pools | — |
| USB 3.2 | controller + PHY | **licensed** | analog PHY | — |
| Root of trust | secure boot, keys, crypto | **open**: OpenTitan (Apache-2.0) | audited open design | planned |
| Peripherals | UART (16550), SPI, I2C/I3C, GPIO, timers | **own** | | UART, syscon/GPIO **run** |
| PLLs, PVT sensors, eFuse, pads | | **foundry / IP partner** | analog | — |
| Wi-Fi/BT, LTE/5G modem | radios | **outside the chip** (separate chips) | modem IP + patent royalties; see `docs/open-source-chip-options.md` | — |

**Plain summary:** all of the digital logic that makes the G1 an Aurora chip (CPU
integration, NPU, interconnect, controllers, peripherals) can be our own or open RTL.
The analog PHYs, the ISP, the video codec and the silicon GPU must be licensed. That
is normal: Apple, Google (Tensor) and MediaTek also license PHYs. None of it is Qualcomm.

### 1.4 GPU plan

Android needs a GPU with a conformant **Vulkan 1.3** driver (Android 15+ makes
Vulkan the main graphics API; GLES runs on top through ANGLE). That decides the plan:

| Stage | GPU | Why |
| --- | --- | --- |
| Simulation and FPGA proof (rev 1 to 2) | **Vortex** (Georgia Tech, open RISC-V GPGPU) | open RTL. Vortex 3.0 (June 2026) added a fixed-function 3D pipeline (rasteriser, texture units) and a Vulkan path through a Mesa back end ("vortexpipe"), and it runs on AMD-Xilinx and Altera FPGAs. It proves the GPU slot, the memory traffic and the driver interface. |
| 6 nm silicon | **licensed mobile GPU**: Imagination IMG BXE/DXT class or Think Silicon NEMA class (glasses-sized) | ships with Android Vulkan/GLES drivers and conformance results. A Vortex GPU without Android-conformant drivers would block the Android launch. |
| Later (optional) | our own GPU grown from Vortex | only once a driver team can carry Vulkan conformance |

To make the swap cheap, the G1 fixes the **GPU slot interface** now (`rtl/gpu/g1_gpu_slot.v`):
a 4 KB control window at `0x4100_0000`, one AXI4 master port into the NoC (128-bit, for
memory traffic), one interrupt line to the PLIC, and its own power and clock domain.
Vortex and a licensed GPU both fit that shape. The Linux driver side is a DRM driver
(Mesa for user space) in both cases.

### 1.5 NPU

The NPU is the Aurora-Nano engine from the IHP test chip, unchanged, scaled out:

| | Test chip (IHP 130 nm) | G1 rev 0 (this repo) | G1 at 6 nm (target) |
| --- | --- | --- | --- |
| Engines | 1 | 1 | 16 |
| MACs per clock per engine | 8 | 8 | 512 |
| Clock | 50 MHz | 50 MHz (FPGA) | 1.0 GHz |
| Peak INT8 | 0.8 GOPS | 0.8 GOPS | 16 TOPS (32 TOPS INT4) |
| Host interface | SPI | SoC bus (MMIO) | AXI slave + DMA master on the NoC |
| Local memory | 1 KB | 1 KB weights | 512 KB SRAM per engine (8 MB total) |

16 × 512 × 2 ops × 1 GHz = 16.4 TOPS. On the 6 nm G1 the NPU gets a DMA engine and an
interrupt; rev 0 already shows the software contract (same register map as the test
chip, driven from Linux user space).

### 1.6 Address map

Revision 0 (implemented):

| Address | Size | Block |
| --- | --- | --- |
| `0x0000_1000` | 4 KB | boot ROM |
| `0x0200_0000` | 64 KB | CLINT (SiFive-compatible: msip, mtimecmp, mtime) |
| `0x1000_0000` | 4 KB | console UART, 16550 register set |
| `0x0C00_0000` | 4 MB | PLIC (sources: 1 UART, 2 NPU, 3 audio, 4 GPU, 5 modem) |
| `0x1010_0000` | 4 KB | syscon: power off `0x5555`, reboot `0x7777`, GPIO |
| `0x1020_0000` | 4 KB | audio: I2S out, PDM microphones |
| `0x4000_0000` | 4 KB | Aurora-Nano NPU |
| `0x4100_0000` | 4 KB | GPU slot |
| `0x4200_0000` | 64 KB | 5G modem subsystem: cell-search receiver, baseband slot at `+0x8000` |
| `0x8000_0000` | up to 1 GB | DRAM |

The full G1 keeps these addresses and adds more peripherals
in `0x1000_0000`–`0x1FFF_FFFF`, accelerators in `0x4000_0000`–`0x4FFF_FFFF`, and DRAM
from `0x8000_0000` up to 16 GB (RV64 physical addresses). It is described by a device tree, so
Linux and Android find every block the standard way.

### 1.7 Software contract

The G1 follows the standard RISC-V platform conventions so that stock Linux and
RISC-V Android run with drivers rather than forks:

* boot: boot ROM, then OpenSBI (M-mode firmware), then U-Boot, then Linux/Android, with a0 = hart id
  and a1 = device tree address. Rev 0 already uses that hand-over (no OpenSBI yet because
  the R1 core runs Linux in machine mode).
* CLINT, PLIC (and later AIA), 16550 UART, syscon power off/reboot: all upstream Linux drivers.
* Application cores: RVA23 profile (RV64GCV + Zba/Zbb/Zbs and the rest of RVA23), Sv39/Sv48 MMU, which
  is what RISC-V Android targets.
* NPU and GPU: device-tree nodes `aurora,nano-npu` and the GPU slot; Linux drivers are the next software step.

**Android on RISC-V today:** AOSP has riscv64 targets, but in 2024 Google removed RISC-V
from the Android Common Kernel builds and has not made it an official, Play-certified
platform. Vendors (for example Alibaba's T-Head, with Android 16) maintain their own RISC-V
Android ports. For Aurora this means a G1 Android build is our own (or a partner's)
AOSP port, with apps from our own store, until Google certifies RISC-V. This is a schedule
and product risk to track, not a hardware blocker.

---

## 2. Revision 0: what runs today

Revision 0 is the **system island** of the G1, written from scratch: the R1 core, bus,
interrupts and timer, console, system controller, the NPU on the bus, the GPU slot, and
the DRAM port. Everything below was run in this repository with Verilator 5.020.

### 2.1 The R1 core

`rtl/core/g1_rv32ima_core.v`, about 500 lines of Verilog, written for the G1:

* RV32I + M + A + Zicsr + Zifencei, machine and user mode, traps and interrupts.
* Multi-cycle: about 4 to 6 clocks per instruction, 32-cycle divider, single-cycle 33×33 multiplier.
* Misaligned accesses trap and Linux emulates them; PMP is not implemented (user mode can reach
  all memory, which is fine for rev 0 and fixed by the MMU cores later).
* `mimpid` = `0x4731_0001` ("G1", rev 1 of the core).

It is a bring-up and always-on core, not the application CPU. Phone-class speed
comes from the RV64 clusters in section 1.

### 2.2 Results

**Bare-metal self test** (`make test`): integer and M-extension corner cases
(division by zero, overflow, MULH variants), atomics (AMO, LR/SC success and failure),
exceptions (misaligned, illegal, access fault, ecall from M and U mode), timer and
software interrupts with WFI, NPU matrix-vector checked against the CPU, GPU slot probe,
PLIC claim/complete and threshold, I2S frame to a codec model, PDM microphone level through
the CIC filter. Result: `RESULT: PASS`, 70k cycles.

**Linux** (`make linux && make boot`): Linux 6.8 is built from source with a 80-line
defconfig (RV32, no MMU, machine mode), the G1 device tree and a small `/init`, then booted on the
simulated SoC. It reaches user space after 1.07 s of simulated time (about 55 M cycles),
and the `/init` shell runs:

```
Aurora G1 rev 0: Linux user space is up (R1 core, RV32IMA, no MMU)
g1> npu
  NPU: y = W x, 32x32 INT8, from Linux user space
  y[0..3] = -178 564 -174 161
  NPU 171 cycles, CPU 26345 cycles, 0 mismatches
g1> mic
  PDM microphone, 4th-order CIC / 64, level = 16384 (of 32767)
  I2S: frame sent to the speaker codec
g1> irqs
  3:        111  RISC-V INTC   7 Edge      clint-timer
  4:         59  SiFive PLIC   1 Edge      ttyS0
g1> info
--- /proc/cpuinfo
isa		: rv32ima_zicsr_zifencei
mmu		: none
uarch		: aurora,r1
mimpid		: 0x47310001
g1> poweroff
[    2.432950] reboot: Power down
```

The NPU computes the 32×32 product about 150 times faster than the R1 core does in
software. The full log is in [`linux-boot-log.txt`](linux-boot-log.txt). The run takes
about 25 s of wall time (about 5.5 M simulated cycles per second).

**FPGA mapping** (`make synth`, Yosys 0.33 to Xilinx 7-series): the whole rev 0 SoC with
256 KB of block RAM maps to about 6,000 LUTs, 3,600 flip-flops, 12 DSP slices and 65 block
RAMs. That fits easily in the Arty A7-100T (63,400 LUTs). The Vivado script and pin file are
in `fpga/arty-a7/` but **have not been run on a board yet**.

### 2.3 Real vs stubbed in rev 0

| Item | State |
| --- | --- |
| R1 core, bus, CLINT, PLIC, UART, syscon/GPIO, audio, NPU on the bus | real RTL, tested in simulation |
| Linux 6.8 boot, NPU from user space | real, tested in simulation |
| GPU | **stub**: the slot answers its ID and a scratch register; no GPU core yet |
| DRAM | real port; behind it a C++ model in simulation, block RAM on the FPGA build |
| Interrupts | PLIC works; Linux runs the UART on interrupts. The NPU and audio interrupts are wired but no Linux driver uses them yet |
| FPGA bitstream | **not yet built**: Vivado needed; Yosys mapping only |
| Linux on FPGA | **not yet**: needs the DDR3 controller (LiteDRAM, open) and an image loader |
| RV64 application cores, MMU, Android | **not yet**: rev 1 and rev 2 |

---

## 3. From revision 0 to 6 nm silicon

### 3.1 Stages

| Stage | What gets built | Proves | Cost | Time |
| --- | --- | --- | --- | --- |
| **Rev 0** (done) | system island, Linux in simulation | the SoC skeleton, the NPU software contract | $0 | done |
| **Rev 0 on FPGA** | Arty A7-100T, then LiteDRAM DDR3 for Linux | real hardware, real UART | ~$300 board | 2 to 4 weeks |
| **Rev 1** | DMA, AXI NoC, 1 to 2 CVA6 RV64 cores with MMU, OpenSBI, stock Linux with MMU, Vortex GPU on FPGA | real Linux userland, GPU slot with a GPU | $5 to 10k (bigger FPGA, e.g. Genesys 2 or VCU118 class) | 4 to 6 months, 2 to 3 engineers |
| **Rev 2** | multi-core RV64 with vector (RVA23), RISC-V Android (AOSP riscv64) booting on FPGA, NPU Android driver | the Android platform on our own SoC | $20 to 50k FPGA (or emulation time), 5 to 8 engineers | 9 to 12 months |
| **Test chips** | NPU and R1 island on open shuttles (IHP 130 nm, GF180, SCL 180 nm) | our RTL works in silicon | €7k to €30k each | 6 to 9 months each |
| **Companion chip** (optional) | NPU + R1 at 22 to 28 nm next to the QCM8550 | a product with revenue before the full SoC | $8 to 15M | 18 to 24 months |
| **Full G1 at N6** | the chip in section 1 | replaces the QCM8550 | **$55 to 100M** | 30 to 40 months |

### 3.2 What the $55 to 100M buys (N6, estimate)

| Item | Estimate | Note |
| --- | --- | --- |
| Engineering team, 50 to 70 people over ~3 years | $25 to 45M | architecture, RTL, verification (the biggest share), physical design, software |
| Licensed IP | $10 to 20M | LPDDR5X PHY, MIPI D/C-PHY, USB 3.2, ISP, video codec, GPU, PLLs; plus royalties per chip |
| EDA tools | $5 to 10M | synthesis, place and route, sign-off, emulation |
| Masks and wafers for 1 to 2 full tape-outs | $8 to 15M | an N6 mask set plus engineering wafers; usually one re-spin |
| Package (PoP), test, qualification, bring-up boards | $3 to 6M | |
| Contingency | $4 to 8M | |

These are planning estimates from public industry ranges, not quotes. Real numbers come
from a design-services partner.

### 3.3 Getting into TSMC

TSMC does not take a start-up's 6 nm design directly. The usual way in is a
**design-services partner** (Value Chain Aggregator) such as Global Unichip (GUC), Alchip,
Faraday or VeriSilicon. They provide the PDK access, the licensed PHYs and much of the physical design,
and they book the wafers. They also bring the foundation IP (memories, standard cells, I/O).
The partner choice also settles which LPDDR5X and MIPI PHYs are used.

### 3.4 What has to be true before the N6 tape-out

1. Rev 2 boots RISC-V Android on FPGA with the NPU driver, and the GPU slot runs the chosen GPU (licensed
   GPU vendors provide an FPGA image for this).
2. A test chip has proven the NPU and the R1 island in silicon.
3. An anchor customer or funding covers the $55 to 100M (see `docs/glasses-funding-requirement.md`).
4. The licensed IP list is fixed with the design partner.

---

## 4. Running it

```
cd g1
sudo apt-get install verilator gcc-riscv64-unknown-elf flex bison bc libssl-dev libelf-dev device-tree-compiler cpio yosys
make test      # bare-metal self test on the simulated SoC (seconds)
make linux     # build Linux 6.8 + /init + device tree from source (~1 min on 4 cores, clones Linux once)
make boot      # boot it and run the NPU demo (~25 s)
make synth     # Yosys mapping of the FPGA build to Xilinx 7-series (~1 min)
```

## Sources

* Vortex 3.0 release (3D pipeline, Vulkan through Mesa, FPGA targets): [Phoronix, June 2026](https://phoronix.com/news/vortex-3.0-risc-v-gpgpu), [github.com/vortexgpgpu/vortex](https://github.com/vortexgpgpu/vortex)
* Android and RISC-V: [Google Open Source Blog, 2023](https://opensource.googleblog.com/2023/10/android-and-risc-v-what-you-need-to-know.html), [Android Authority on the 2024 kernel removal](https://androidauthority.com/android-drop-risc-v-kernel-3438330), [heise on Alibaba's Android 16 RISC-V work](https://heise.de/-11308808)
* XiangShan and CVA6 open cores: [SemiWiki](https://semiwiki.com/ip/risc-v/366485-two-open-risc-v-projects-chart-divergent-paths-to-high-performance), [Hot Chips 2024 XiangShan talk](https://www.hc2024.hotchips.org/assets/program/conference/day2/29_HC2024.ChineseAcademy.XiangShan.Kaifan.final.pdf)
* TSMC N6 process: [TSMC N7/N6 platform](https://www.tsmc.com/english/dedicatedFoundry/technology/platform_DCE_N7_N6)
* Earlier Aurora analysis of the G1 business case and modem options: `docs/open-source-chip-options.md` (PR #13)
