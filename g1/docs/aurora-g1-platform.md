# Aurora G1 platform: everything the glasses need, without Qualcomm

The [G1 SoC spec](aurora-g1-soc-spec.md) describes the main chip. This document covers
the rest of the platform: **every function the Qualcomm QCM8550 and its companion chips
give the glasses today**, and how the Aurora platform provides each one. For each function it says
whether we **design it** (our RTL inside the G1), **license it** (IP inside the G1), or use a
**companion chip** from a vendor other than Qualcomm.

Short answer: the glasses can be built with **no Qualcomm part at all**. The G1 holds the
compute, graphics, AI, audio processing, camera and display pipelines and security. The
radios (5G, Wi-Fi/Bluetooth, GNSS), the power-management chip and the analog audio stay
separate chips. That is also how the Qualcomm platform does it: it uses separate Qualcomm chips for
Wi-Fi, the RF transceiver, power and audio.

## 1. What the Qualcomm platform gives us today

From the current main board (`docs/glasses-board.md`):

| Function | Qualcomm platform today | Where it lives |
| --- | --- | --- |
| CPU | Kryo (Arm) 1+4+3, 3.2 GHz | QCM8550 die |
| GPU | Adreno 740 | QCM8550 die |
| AI | Hexagon NPU, ~48 TOPS | QCM8550 die |
| Audio and sensor DSPs | Hexagon aDSP / sensor DSP | QCM8550 die |
| Camera | Spectra ISP | QCM8550 die |
| Video | 8K encode / decode | QCM8550 die |
| Display | 2 × DSI, display processor | QCM8550 die |
| 5G / LTE modem | X70-class baseband | QCM8550 die |
| 5G RF transceiver + RF power | SDR735-class + PMR735D | separate Qualcomm chips |
| Wi-Fi 7 / Bluetooth 5.3 | FastConnect 7800 | separate Qualcomm chip |
| GNSS | engine in the SoC + external LNA | QCM8550 die |
| Power management | PMK8550, PM8550, PM8550VS/VE, PM8010 (5 to 8 chips) | separate Qualcomm chips |
| Audio codec | codec + amps, SoundWire | separate chips |
| Security | Qualcomm SPU / TrustZone | QCM8550 die |
| Memory, storage | LPDDR5X 16 GB PoP, UFS 4.0 | memory vendors |

## 2. The Aurora platform, function by function

**D** = we design it (RTL in the G1) · **L** = licensed IP in the G1 · **C** = companion chip
(not Qualcomm) · **R** = runs in this repository today (simulation).

| Function | Aurora platform | How | Vendors / source | Status |
| --- | --- | --- | --- | --- |
| Application CPU | 2 big + 4 little RV64 (RVA23) | D (open cores) | XiangShan-class big, CVA6-class little | planned |
| System / always-on CPU | R1 core, RV32IMA | **D** | ours | **R**: boots Linux |
| GPU | mobile GPU with Android Vulkan/GLES drivers | L in silicon, D (Vortex) on FPGA | Imagination (IMG BXE/DXT class), Think Silicon (NEMA class); Vortex open | GPU slot **R** (no GPU core yet) |
| AI / NPU | Aurora-Nano array, 16 TOPS INT8 | **D** | ours | 1 engine **R** |
| Interrupt controller | RISC-V PLIC (AIA later for Android) | **D** | ours | **R**: Linux UART runs on interrupts |
| Audio front end | I2S/TDM to codec and amps, PDM for 3 to 4 microphones, CIC decimation | **D** | ours | **R**: I2S out, PDM mic in |
| Audio DSP (wake word, beamforming, echo and noise cancelling) | always-on audio island: R1 core + small NPU engine + the audio front end | **D**, with an optional L | ours; optional Cadence Tensilica HiFi (HiFi 5 / HiFi iQ) if we want its codec and voice software catalogue | front end **R**; island planned |
| Sensor hub | IMU, compass, baro, light fusion while the big cores sleep | **D** | runs on the R1 core in the always-on island | planned |
| Camera input | 2 × MIPI CSI-2 | D controller + L PHY | PHY from the design partner or Synopsys/Cadence/Mixel | planned |
| ISP | demosaic, HDR, noise reduction, 3A, 12 MP | **L** | VeriSilicon and similar ISP vendors | — |
| Video codec | H.264/H.265/AV1, 4K30 | **L** | Chips&Media, Allegro DVT, VeriSilicon (Hantro) class | — |
| Display | 2 × MIPI DSI + display engine (scaling, lens-distortion correction, overlay) | D controller and engine + L D-PHY | PHY from the design partner | planned |
| Memory | LPDDR5X-8533, 64-bit, 16 GB PoP | D controller + L PHY | PHY from the design partner (Synopsys/Cadence) | DRAM port **R** |
| Storage | UFS 3.1/4.0 2-lane (or eMMC 5.1 for cost) | L UFS controller + M-PHY; eMMC controller can be D | design partner / Synopsys / Cadence | — |
| USB | USB 3.2 Gen 1 (charging, debug, tethering) | L controller + PHY | design partner | — |
| Security | root of trust, secure boot, crypto, key storage | **D (open)** | OpenTitan | planned |
| Clocks, PLLs, temperature and voltage sensors, eFuse, I/O pads | | foundation IP | TSMC / design partner | — |
| **5G / LTE** | 5G RedCap with LTE fallback, VoNR/VoLTE | **C** in version 1 | **MediaTek T300** (RedCap SoC with baseband *and* RF transceiver, Rel-17, 227/122 Mbps, PCIe + USB to the host, aimed at wearables and light AR) or **UNISOC V517** (RedCap, 226/120 Mbps, PCIe/USB/SDIO) | — |
| 5G RF front end | power amps, LNAs, switches, filters, antenna tuners | C | Qorvo, Skyworks, Murata (as in every phone) | — |
| eSIM | eUICC chip | C | SIM vendors (Thales, G+D, Kigen class) | — |
| Wi-Fi / Bluetooth | Wi-Fi 6E or 7 + Bluetooth LE Audio | C | Infineon AIROC Wi-Fi 7 combos, NXP (IW612 class, Wi-Fi 6 + BT + Thread), MediaTek, Realtek | — |
| GNSS | dual-band L1 + L5 | C | u-blox F11 (about 7 mW in low-power mode), Broadcom BCM4778 class | — |
| Power management | about 15 to 25 rails for G1, memory, radios, displays | C | v1: off-the-shelf multi-rail PMICs (TI, ROHM, NXP, Renesas) + charger; v2: a custom "Aurora PM1" PMIC with a PMIC partner | — |
| Audio codec and speaker amps | DACs/ADCs, class-D amps for the temple speakers | C | Cirrus Logic, Analog Devices (has an open-ear AR glasses audio platform), Realtek | — |
| Display drivers | microLED panel drivers | C (with the display) | display module vendor | — |

### Why some functions stay as separate chips

* **Radios (5G, Wi-Fi/BT, GNSS)** need RF analog design on processes made for RF, years of
  certification, and for cellular, a modem protocol stack and patent licences. Even
  Qualcomm puts Wi-Fi and the 5G RF transceiver in separate chips. A companion modem also keeps
  carrier certification on a part that is already certified.
* **Power management** runs at battery voltage with large switches on a BCD (high-voltage
  analog) process, not on 6 nm. Every phone SoC uses a separate PMIC.
* **Analog audio** (speaker amps, microphone ADCs) also needs a mixed-signal process. The G1 keeps all the
  digital audio work inside: the interfaces, filtering and DSP.

## 3. 5G: companion chip now, inside the G1 later

| | **G1 + companion modem** (recommended for v1) | **G1-5G** (modem inside, later) |
| --- | --- | --- |
| What | G1 talks to a MediaTek T300 or UNISOC V517 over PCIe | licensed 5G RedCap baseband (Ceva PentaG2-Lite) + protocol stack inside the G1; RF transceiver stays a separate chip at first |
| 5G performance | RedCap, about 220 Mbps down / 120 Mbps up | the same class (RedCap) |
| Extra development cost | about $1M to $3M (integration, antennas, carrier certification) | **+$85M to $150M** over the G1 (team of 40 to 70, modem IP and stack, 3GPP and carrier certification); see `docs/open-source-chip-options.md` |
| Extra time | none on the SoC schedule | +12 to 24 months |
| Per-unit cost | modem chip (estimate $8 to $15) + RF front end | modem silicon area inside the G1 (cheaper per unit at high volume) |
| 5G patent royalties | about $15 to $25 per device either way (paid by the device maker) | same |
| Qualcomm involved? | no (MediaTek or UNISOC silicon) | no (Ceva IP), but Qualcomm still holds 5G patents, which every 5G device licenses |

**Recommendation:** v1 ships with the companion modem. The G1 reserves a PCIe lane, a
wake GPIO and the power rails for it, so G1-5G can drop the companion chip later without
board-level redesign of the rest.

Note on patents: a 5G device pays standard-essential-patent royalties to Qualcomm,
Nokia, Ericsson and others whichever chips it uses. "No Qualcomm chip" is fully possible.
"No Qualcomm royalty" is not, for any 5G product.

## 4. Platform block diagram

```
                                   +------------------------------- glasses frame ----------------------------+
   2 x microLED  <== MIPI DSI ==   |  +---------------------------- Aurora G1 (TSMC N6) --------------------+ |
   displays                        |  | 2 big + 4 little RV64 | GPU (licensed / Vortex) | NPU 16 TOPS (ours)  | |
                                   |  | ISP [L] | video [L] | display engine + DSI [D+L PHY]                  | |
   12 MP camera  == MIPI CSI-2 ==> |  | always-on island: R1 core, PLIC, audio front end, sensor hub,     | |
   tracking cam  == MIPI CSI-2 ==> |  |   keyword-spotting NPU engine, OpenTitan root of trust  [all D]   | |
                                   |  | LPDDR5X ctrl [D] + PHY [L] | UFS [L] | USB 3.2 [L] | SPI/I2C/I3C/UART [D]| |
   LPDDR5X 16 GB (PoP) <========>  |  +------+---------+---------+----------+------------+-----------------+ |
   UFS 256 GB <=================>  |         | PCIe    | SDIO/PCIe| UART     | I2S / PDM   | I2C/SPMI         |
                                   |    5G RedCap   Wi-Fi/BT    GNSS       audio codec   PMIC(s) + charger   |
                                   |    MediaTek    Infineon/   u-blox F11 + amps        TI/ROHM/NXP, later  |
                                   |    T300 or     NXP/MediaTek            Cirrus / ADI  Aurora PM1         |
                                   |    UNISOC V517                         3-4 PDM mics -> G1 directly        |
                                   |    + RF front end (Qorvo/Skyworks/Murata) + eSIM                         |
                                   +--------------------------------------------------------------------------+
```

## 5. Chip count and parts cost (planning estimates)

| Part | Qualcomm platform | Aurora platform | Aurora estimate (volume) |
| --- | --- | --- | --- |
| Main SoC | QCM8550 | Aurora G1 | $8 to $10 cost, $15 to $25 if sold to others |
| Memory + storage | LPDDR5X 16 GB + UFS 256 GB | same | $55 to $95 (market priced) |
| Cellular | on the QCM8550 die + SDR735 + PMR735D | MediaTek T300 or UNISOC V517 | $8 to $15 |
| RF front end + eSIM | yes | yes | $4 to $8 |
| Wi-Fi / Bluetooth | FastConnect 7800 | Infineon / NXP / MediaTek combo | $3 to $6 |
| GNSS | in the SoC | u-blox F11 class | $2 to $4 |
| Power | 5 to 8 Qualcomm PMICs | 2 to 4 PMICs + charger (v1), 1 custom PMIC (v2) | $3 to $6 |
| Audio | codec + amps | codec + amps (mics go straight to the G1) | $1.50 to $3 |
| **Total for these parts** | | | **about $85 to $150** |

These are planning estimates, not quotes; memory dominates and follows the market.
The two extra chips Aurora needs (modem and GNSS) replace blocks that sit on the Qualcomm die, while the
Aurora platform drops 3 to 5 Qualcomm power and RF chips.

## 6. What it adds to the G1 program cost

| Item | Extra cost | Note |
| --- | --- | --- |
| G1 SoC at N6 (from the SoC spec) | $55M to $100M | already includes GPU, ISP, video, PHY licences |
| Always-on audio island (ours) | $1M to $2M | front end already written (this repo) |
| Cadence HiFi DSP licence (optional) | $1M to $3M + royalty | only if we want its voice and codec software |
| Companion modem integration and certification | $1M to $3M | v1 |
| Custom PMIC "Aurora PM1" (optional, v2) | $5M to $10M | smaller board, lower power; v1 uses off-the-shelf PMICs |
| **Complete platform, v1** | **about $57M to $108M** | |
| Modem inside (G1-5G), later | +$85M to $150M | only with an anchor customer |

## 7. What was built for this in the repository

Two more blocks of the G1 are now real RTL and tested (see `g1/README.md`):

* **PLIC interrupt controller** (`rtl/periph/g1_plic.v`, SiFive layout, Linux `riscv,plic0`):
  31 sources, priorities, threshold, claim and complete. Linux 6.8 now takes the console
  UART on interrupts through it (`/proc/interrupts` shows `SiFive PLIC 1 ttyS0`).
* **Audio front end** (`rtl/periph/g1_audio.v`): I2S transmitter with a 32-sample FIFO for
  the speaker codec, and a PDM microphone receiver with a 4th-order CIC filter (3.072 MHz
  to 48 kHz). In simulation a microphone model sends a constant half-scale signal and the
  filter settles at exactly 16384 of 32767. The I2S frame arrives intact at a codec model. Both work from Linux
  user space (`mic` command in the demo shell).

Remaining G1 blocks follow the order in the SoC spec: DMA and AXI network, a CVA6 RV64 core
with MMU, then Vortex in the GPU slot on FPGA.

## Sources

* MediaTek T300 (RedCap SoC with integrated RF, PCIe/USB, wearables and light AR): [mediatek.com](https://www.mediatek.com/products/iot/modem-based-iot/mediatek-t300)
* UNISOC V517 (5G RedCap, interfaces, speeds): [unisoc.com](https://www.unisoc.com/en/product/WA-IoT/V517)
* Infineon AIROC Wi-Fi 7 combos: [infineon.com](https://www.infineon.com/products/wireless-connectivity/airoc-wi-fi-plus-bluetooth-combos/wi-fi-7); NXP IW612: [nxp.com](https://www.nxp.com/assets/block-diagram/en/IW612.pdf)
* u-blox F11 dual-band low-power GNSS: [CNX Software, July 2026](https://www.cnx-software.com/2026/07/06/u-blox-f11-low-power-dual-band-gnss-chips-and-modules-consume-just-7mw-in-leap-mode/); Broadcom BCM4778: [Broadcom](https://investors.broadcom.com/news-releases/news-release-details/broadcom-introduces-worlds-lowest-power-l1l5-gnss-receiver)
* Cadence Tensilica HiFi iQ voice/audio DSP (January 2026): [Business Wire](https://www.businesswire.com/news/home/20260121788959/en/)
* ADI audio platform for open-ear AR glasses: [DigiKey](https://www.digikey.com/en/articles/adi-platform-provides-tools-for-developing-ar-glasses); Cirrus Logic AR/VR audio: [cirrus.com](https://cirrus.com/applications/wearables/ar-vr-headsets)
* TI TPS65219 PMIC (example off-the-shelf PMIC for application processors): [ti.com](https://www.ti.com/product/TPS65219)
* Earlier Aurora modem and royalty analysis: `docs/open-source-chip-options.md`
