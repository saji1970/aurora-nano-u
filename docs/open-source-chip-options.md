# Open-source chip designs for the glasses, and a custom glasses chip

Dec 8, 2026 · Saji Pillai

## Short answer

Yes, there are real open-source chip designs, and some of them run Linux. None of them can replace the Qualcomm QCM8550 as the glasses' main chip. No open design has a 5G modem, a phone-class GPU with Android drivers, or the power efficiency of a 4 nm part. Building one would also cost tens of millions of dollars in a commercial process, which is more than the whole $17.7M ask.

Where open source does fit is the **co-processor**. Aurora-Nano is already in that role, and its teaching-scale version in this repository already targets IHP SG13G2, an open process. Open RISC-V cores, open NPU designs and cheap open shuttles can grow that chip step by step while the QCM8550 stays the main chip.

Research was done in Chrome (Claude in Chrome) on Dec 8, 2026, plus web search. Sources are listed at the end.

## The options

### Application processors that can run Linux

| Design | What it is | Proven in silicon | Main chip for the glasses? |
| --- | --- | --- | --- |
| **XiangShan** (ICT, Chinese Academy of Sciences; Mulan PSL v2) | High-performance out-of-order RISC-V core. Kunminghu V2 is RVA23-compatible, the profile Ubuntu and Android target on RISC-V. | Yes. The project lists tape-outs by SpacemiT, Innosilicon and others. | No. It is a CPU core only: no GPU, modem, camera ISP or display pipeline. Building a full SoC around it in an advanced node is a commercial chip program. Building the RTL alone needs about 128 GB of RAM. |
| **OpenHW CVA6 / PULP Cheshire** (ETH Zurich) | In-order 64-bit RISC-V core and a ready Linux SoC around it. | Yes. **Basilisk** (2025) is the largest fully open SoC so far: CVA6 on IHP 130 nm, 34 mm², 62 MHz at 1.2 V, 124 MB/s DRAM, USB 1.1 and video out. | No. Basilisk shows the limit of open processes: it is about 50 times slower than one QCM8550 core, with 1/500th of the memory bandwidth. |
| **Chipyard** (UC Berkeley: Rocket, BOOM, Gemmini) | Generator for whole RISC-V SoCs, with the Gemmini matrix accelerator. | Yes, many research chips. | No for the same reasons. Gemmini is useful as a reference for the NPU. |
| **T-Head OpenC910 / OpenC906** (Alibaba, Apache 2.0) | Open versions of production RISC-V cores. | Yes, the commercial versions ship in TH1520 boards. | No. Same gaps. Older than RVA23. |
| **lowRISC OpenTitan** | Open root-of-trust (secure boot, key storage). | Yes, shipping in production. | No, but it is a good candidate for a security block in a future custom chip. |

The closest real chip to "open-source glasses chip" is the **SpacemiT K3**. It is a commercial RISC-V SoC, not an open design: 8 X100 cores at up to 2.4 GHz, RVA23, a 60 TOPS AI engine, and Android 16 being ported by BayLibre. Early benchmarks put it a little above a Rockchip RK3588, well below the QCM8550. It has no modem and no 3D GPU driver yet. It is a reasonable RISC-V development board to watch, not a glasses chip.

### AI and graphics IP

| Design | What it is | Fit |
| --- | --- | --- |
| **NVDLA** (NVIDIA) | Open deep-learning accelerator from 2017, with its own permissive licence. Little maintenance since. | Reference only. Aurora-Nano is already more specific to language models. |
| **Gemmini** (Berkeley) | Systolic-array matrix engine that plugs into Chipyard SoCs. | Good reference for scaling Aurora-Nano's matrix engine. |
| **Vortex** (Georgia Tech) | Open RISC-V GPGPU with OpenCL, Vulkan, a ray-tracing unit and tensor cores. Proven on FPGAs, reaching 25.6 GFLOPS at 200 MHz on a large FPGA. | Research only. The Adreno 740 in the QCM8550 is thousands of times faster, with production Android drivers. |

### Modem

There is **no open-source 5G modem chip**. OpenAirInterface and srsRAN are open 5G software stacks that run on PCs with lab radios. They are for base stations and testing, not for a phone-sized chip, and certification would still be needed. 5G has to come from Qualcomm (on-die in the QCM8550) or a certified module.

## How to get an open design made into a chip

| Route | Process | Cost and output | Timeline | Fit for Aurora-Nano-U |
| --- | --- | --- | --- | --- |
| **Tiny Tapeout** | SKY130, IHP SG13G2, GF180 | Pay per tile. Tiles are tiny (about 1,000 cells on GF180), so far too small for the 38,700-cell Aurora-Nano-U. | 6 to 9 months from submission to chips | Only for test pieces |
| **IHP open MPW** | IHP SG13G2 130 nm | Free or low-cost seats for universities and research. The repo's design already targets this process. | About 6 to 9 months | **Best fit now** |
| **wafer.space** (Tim Ansell, Singapore) | GF180MCU | About $7,000 for 1,000 bare dies, some mounted on small boards | Several months per run | Good second option. Needs a port from IHP to GF180. |
| **ChipFoundry** (founded by former Efabless staff) | SKY130 | Multi-project shuttles. A run only goes ahead if at least half the slots are filled. | Runs can slip to the next shuttle | Possible, less predictable |
| **Commercial node** (TSMC N5/N3 via an ASIC services firm) | 5 nm or 3 nm | Mask set and engineering are tens of millions of dollars for a full SoC. A small co-processor on a shared shuttle is roughly $0.5M to $3M. | 12 to 24 months | Later product version of Aurora-Nano |

Efabless, which ran the earlier free Google-sponsored shuttles, shut down in early 2025. ChipFoundry and wafer.space are the community's replacements.

## Comparison with the QCM8550

| | QCM8550 | Best open option |
| --- | --- | --- |
| Process | 4 nm | 130 nm open PDK (Basilisk), or a commercial node at your own cost |
| CPU | 8 cores up to about 3.2 GHz | 62 MHz in silicon (Basilisk). XiangShan is fast but needs a commercial node. |
| GPU | Adreno 740 with Android drivers | Vortex, FPGA research only |
| AI | 48 TOPS | Aurora-Nano design target 2 TOPS INT8 (3 nm). Teaching chip is far smaller. |
| 5G modem | On die | None exists |
| Android | Supported by Qualcomm | RISC-V Android is still being ported (BayLibre on SpacemiT K3) |
| Power for glasses | Can be capped near 1.5 to 3 W | An open 130 nm chip is far less efficient per operation |

## Recommendation

1. Keep the **QCM8550 as the main chip**. Nothing open comes close for 5G AI glasses.
2. Make **Aurora-Nano the open-source chip** of the project. Submit the existing IHP SG13G2 design to the next IHP open shuttle, and keep wafer.space GF180 as a backup.
3. Borrow from open designs to grow it: Gemmini and NVDLA for the matrix engine, a small CVA6 or Rocket core as its controller, and OpenTitan if it ever needs its own secure boot.
4. Watch the **SpacemiT K3** as a RISC-V development board, not as a glasses chip.

## Could the open designs become one glasses chip?

Saji asked whether the open designs above could be put together into a single custom chip for smart glasses and sold. Short answer: yes for the digital core, no for the whole chip. About half of a glasses SoC can come from open designs. The rest (memory PHY, camera and display PHYs, ISP, video encoder, radios) has to be licensed or left off the chip, as it is for every startup chip company.

### Block by block

| Block | Open source option | Production-ready? | What to do |
| --- | --- | --- | --- |
| CPU cluster | XiangShan Nanhu V5 (2 big cores) + CVA6 or OpenC906 (2 small cores) | Partly. Cores are proven in silicon, but each needs months of extra verification. | Use open cores. This saves an Arm licence and royalty. |
| NPU | Aurora-Nano (own), with Gemmini and NVDLA as references | Aurora-Nano is design-stage; its 130 nm test chip is in this repo | Own design. This is the part that makes the chip different. |
| GPU | Vortex | No. Research grade, no Android driver. | Leave a 3D GPU out of version 1. Glasses with a small HUD need a 2D compositor and display controller, not a gaming GPU. |
| ISP (camera processing) | Only research projects | No | **License** (for example VeriSilicon or Arm Mali-C class ISPs), or pair with an external ISP chip as BES2800 glasses do. |
| Video encoder (H.264/H.265) | None production grade | No | **License** (Chips&Media, Allegro, VeriSilicon) and pay patent pool royalties. |
| Memory (LPDDR4X/5) | Controllers exist (LiteDRAM); no PHY for advanced nodes | Controller only | **License** controller and PHY (Synopsys, Cadence). |
| Camera and display links (MIPI CSI-2, DSI) | Open controllers on FPGAs; no PHY | Controller only | **License** the D-PHY or C-PHY. |
| USB, I2C, SPI, UART, timers | Many open blocks (PULP, OpenTitan peripherals) | Yes | Use open. |
| Security (secure boot, keys) | OpenTitan | Yes | Use open. Pairs well with the privacy LED in the camera design. |
| Wi-Fi 6 and Bluetooth | None | No | External combo chip in version 1. A licensed radio on-chip later. |
| 5G modem | **None exists** | No | External 5G RedCap module, or keep a Qualcomm part. Licensing a 5G modem core is possible only from a handful of vendors and costs tens of millions of dollars plus certification. |
| Power management | None | No | External PMIC. |

### Proposed chip: Aurora G1

A glasses SoC for display-less and small-HUD AI glasses, the largest part of the market. It aims at the space between the Bestechnic BES2800 (cheap, RTOS only, weak AI) and the Qualcomm AR1 (strong, expensive).

| Item | Target |
| --- | --- |
| Process | TSMC N6 (6 nm). N12 for a cheaper, slower first version. |
| Die | About 25 to 35 mm² |
| CPU | 2 XiangShan cores at about 1.8 GHz + 2 small cores, RVA23, runs Linux. Android is possible but RISC-V Android is still young. |
| NPU | Aurora-Nano, 4 to 8 TOPS INT8, sized for a 1B to 3B language model and camera vision |
| ISP | Licensed, 12 MP photo, 4K30 video, two cameras |
| Video | Licensed H.264/H.265 encoder |
| Display | 2D compositor, MIPI DSI for one or two microdisplays |
| Memory | LPDDR4X or LPDDR5, 2 to 4 GB in a stacked package |
| Security | OpenTitan root of trust, hardware camera privacy lock |
| Radios | External Wi-Fi/BT chip; optional external 5G RedCap module |
| Power | Under 1 W typical while recording, under 10 mW standby |

### Cost, timeline and team

All figures are estimates from industry rules of thumb, not quotes.

| Item | N6 | N12 (cheaper first version) |
| --- | --- | --- |
| Engineering team (salaries over the program) | $25M to $45M | $15M to $25M |
| Licensed IP (DDR, MIPI, USB PHYs, ISP, video) | $4M to $10M plus royalties | $3M to $7M |
| EDA tool licences | $8M to $15M | $5M to $8M |
| Test chip on a shared shuttle | $0.3M to $0.6M | $0.2M to $0.4M |
| Full mask set and first production wafers | $5M to $10M | $2M to $4M |
| A respin (budget for one) | $5M to $10M | $2M to $4M |
| Software (Linux BSP, NPU compiler, drivers) | $5M to $10M | $4M to $8M |
| **Total to a production chip** | **$55M to $100M** | **$30M to $55M** |

Industry studies put a full 5 nm-class design at $240M or more, but those are large chips with all-new IP. A small glasses chip that reuses open cores and licensed blocks costs far less, but still far more than the project's current $17.7M ask.

Timeline: about 6 months of architecture and IP selection, 15 to 18 months of design and verification, a test chip in the middle, then 4 to 6 months from tape-out to working silicon and 6 months of qualification. That is **30 to 40 months to a sellable chip**.

Team at peak: about 50 to 70 people. Roughly 15 architecture and RTL, 15 verification, 8 physical design, 5 analog and IP integration, 5 silicon validation and test, 12 to 20 software (kernel, drivers, NPU compiler, SDK), plus program, quality and customer support.

## Versions with the modem inside

Saji asked for a version with the modem on the chip. There are three ways to do it. All three use licensed modem IP, because no open-source cellular modem exists.

### What the modem needs, checked against sources

- **Baseband IP can be licensed.** Ceva's PentaG2 is the main licensable 5G baseband platform. Its "Lite" version covers LTE Cat-1 and 5G RedCap and is meant for building into an SoC. Its "Max" version covers full 5G phones and mmWave. It includes the signal processing hardware and the lowest software layer (L1). The rest of the protocol stack and its testing come from a partner or an in-house team. United Micro Technology is building a 5G RedCap SoC with it, so a smaller company can take this route.
- **The radio is not included.** Baseband IP is digital. Every variant still needs an RF transceiver (designed in-house, licensed, or a separate chip), plus the power amplifiers, filters, switches and antenna tuning that every cellular device has outside the chip.
- **Patent royalties are larger than "a few dollars" for 5G.** Published 5G rates: Qualcomm 2.275% of the device price (single-mode 5G) or 3.25% (multi-mode), with the device price capped at $400. Nokia charges a €3 cap and Ericsson $2.50 to $5. That adds up to roughly $15 to $25 per 5G device, and more once other patent holders are counted. Device makers usually pay these, not the chip vendor, so they land on the glasses' cost either way. A $399 pair of glasses would pay about $13 to Qualcomm alone. LTE-only royalties are lower but not zero.
- **Certification is a big project for a modem chip.** A device that uses a certified module pays about $20,000 to $40,000 in lab fees. A custom radio design costs $60,000 to $100,000 or more per device and takes 2 to 4 months, plus $5,000 to $15,000 per carrier. A new modem chip also has to pass full 3GPP conformance (GCF and PTCRB) and each big carrier's lab and field tests. Our estimate is $10M to $30M and 12 to 18 months for 5G, and less for LTE Cat-1.

So the earlier rough estimate holds up. A full 5G modem inside at least doubles the cost and adds 1 to 2 years. The one correction is that 5G patent royalties are $15 to $25 per device, not a few dollars.

### The three versions

| | **G1** (modem outside) | **G1-LTE** (LTE Cat-1 inside) | **G1-5G** (5G RedCap inside) |
| --- | --- | --- | --- |
| What the glasses get | Wi-Fi/BT; 4G or 5G through an external module or the phone | Phone-free LTE: up to 10 Mbps down, 5 Mbps up. Enough for voice assistant, messages, navigation, photo upload; marginal for live 1080p streaming. | 5G RedCap: about 85 to 150 Mbps down. Enough for live video and cloud AI. Full-speed 5G (mmWave, carrier aggregation) left out on purpose. |
| Modem IP | None | Ceva PentaG2-Lite (Cat-1 configuration) or a similar LTE IoT core, plus an LTE protocol stack | Ceva PentaG2-Lite (RedCap), 5G and LTE protocol stack |
| RF | External module | External LTE transceiver chip at first; on-chip in a later version | External or licensed 5G transceiver; on-chip RF at N6 is a major analog project |
| Extra die area at N6 | 0 | About 3 to 5 mm² | About 8 to 12 mm² |
| Total die | 25 to 35 mm² | 28 to 40 mm² | 35 to 47 mm² |
| Extra team at peak | 0 | About 15 to 25 (modem DSP, protocol software, RF, test) | About 40 to 70 |
| Total team at peak | 50 to 70 | 65 to 95 | 90 to 140 |
| Modem IP and stack licences | 0 | $3M to $8M | $10M to $25M |
| RF transceiver (license or design) | 0 | $2M to $6M | $10M to $30M |
| Conformance, carrier certification, field trials | Device level only | $3M to $8M | $10M to $30M |
| **Total cost to a production chip** | **$55M to $100M** | **$80M to $140M** | **$140M to $250M** |
| Time to a sellable chip | 30 to 40 months | 36 to 48 months | 48 to 60 months |
| Chip cost to make (incl. external RF chip) | $8 to $10 | $11 to $15 | $16 to $24 |
| Chip price | $15 to $25 | $22 to $32 | $35 to $50 |
| Patent royalties (paid by the glasses maker) | Paid on the external module | About $2 to $5 per device (our estimate) | About $15 to $25 per device |
| Main rival setup | AR1 + phone, or BES2800 + ISP | Unisoc W517 (4G built in); any chip + a $2 to $4 Cat-1 bis chip | QCM8550 / AR1 + external 5G module |

All costs and prices are estimates from industry rules of thumb, not quotes.

### Recommendation on the modem

1. **Version 1 keeps the modem outside (G1).** Glasses can use the phone, Wi-Fi, or a small external module. This is the version that can be funded and shipped.
2. **LTE Cat-1 inside (G1-LTE) is the version 2 candidate, but it saves less than it looks.** Separate Cat-1 bis chips from Unisoc, ASR and others already cost only a few dollars. Building it in adds about $25M to $40M and a year of work to save $2 to $4 per pair of glasses and some board space. Do it only if a customer needs phone-free glasses and the board space matters.
3. **5G inside (G1-5G) only with an anchor customer and $150M or more.** It competes directly with Qualcomm, which owns both the modem and the most 5G patents. The cost to build it is more than the whole Aurora glasses ask several times over.
4. **The Aurora glasses stay on the QCM8550**, which already has 5G on the die and paid-up certification.

## Is selling the chip a good business?

### Market

- IDC counted 3.55 million smart eyewear units shipped worldwide in Q2 2026: 2.49 million audio and camera glasses, 0.51 million AR glasses and 0.55 million VR/MR headsets. That puts glasses at roughly 12 million units a year in 2026.
- IDC forecasts the category growing 26% in 2026, 40% in 2027 and 26% in 2028, so glasses could reach roughly 25 to 30 million units a year by 2029.
- Meta held 68.7% of the market in Q2 2026. Meta uses Qualcomm and is reported to be working with MediaTek on custom chips, so that share is closed to a newcomer. The market open to Aurora G1 is the other 30%: about 4 million units today and maybe 8 to 10 million by 2029.

### Competitors

| Vendor | Chip | Position |
| --- | --- | --- |
| Qualcomm | AR1 Gen 1, AR1+ Gen 1, AR2, XR2 | Owns the high end (Ray-Ban Meta). Strong ISP, NPU and Android. |
| Bestechnic | BES2800 (6 nm) plus an external ISP (Sigmastar SSC309QL, SuperAcme) | Mid-market in China (Xiaomi, Alibaba). Very low power and cost, RTOS only, weak on-device AI. |
| MediaTek / Airoha | Custom chips for Meta; Airoha audio chips | Strongest possible challenger at the high end. |
| Unisoc | W517 (12 nm, 4G built in) | Android glasses that work without a phone. |
| Rockchip, Realtek | RK3588 for tethered compute; RTL8763E for low-end camera glasses | Niche and low-cost segments. |
| Chinese RISC-V vendors | SpacemiT, T-Head (XuanTie) | Not in glasses yet, but have the cores and state backing to enter fast. |

### Price and margins

- Industry teardown estimates put Ray-Ban Meta's bill of materials at $135 to $150, with the AR1, memory and RF taking 37% to 50% of it. The AR1 chip alone likely sells for roughly $30 to $50 (our estimate). BES2800-class chips sell for well under $10.
- Aurora G1 could sell at **$15 to $25**. At N6, a 30 mm² die costs about $5 to $7 and packaging and test about $2 to $3, so the chip costs about $8 to $10. That gives a 50% to 60% gross margin, normal for a fabless chip company.
- Break-even: with $60M to $100M of development, plus about $10M to $15M a year of running costs, at about $10 of gross profit per chip, the company needs roughly **8 to 12 million chips sold** to pay back. That is 2 to 3 years of most of the open market at 2029 volumes.

### Verdict

It can be a good business, but only with an anchor customer and $60M to $100M of funding. A chip company without a committed glasses brand ships into a market that is 70% closed (Meta) and contested from below by very cheap Chinese chips. The open-source cores lower the licence bill, not the main costs, which are people, tools and masks.

The open-source angle does give three real advantages: no Arm royalty, a chip that can be audited for privacy (which IDC flags as the category's growing problem), and an AI engine (Aurora-Nano) designed for language models from the start.

### Suggested path

1. **Now, under $0.2M:** tape out the Aurora-Nano-U test chip on the IHP open shuttle. This proves the team can deliver silicon.
2. **Next, $8M to $15M:** build Aurora-Nano as a small NPU companion chip on N12 or 22 nm that sits beside a Qualcomm or Bestechnic main chip in other companies' glasses. It is sellable in about 24 months and much cheaper.
3. **Then, $60M to $100M:** build the full Aurora G1 SoC, once one or two glasses brands commit to volume.
4. Keep the Aurora glasses on the QCM8550 throughout.

## Sources

- XiangShan repository, versions and tape-outs: https://github.com/OpenXiangShan/XiangShan
- Basilisk paper (Hot Chips 2025): https://arxiv.org/abs/2505.10060
- Vortex GPGPU: https://github.com/vortexgpgpu/vortex
- Tiny Tapeout: https://tinytapeout.com/
- wafer.space pricing and the Efabless shutdown: https://tinytapeout.com/news/wafer-space-partnership/
- ChipFoundry shuttles: https://tinytapeout.com/news/chipfoundry-sponsor/
- SpacemiT K3 benchmarks: https://www.cnx-software.com/2026/01/23/spacemit-k3-16-core-risc-v-soc-system-information-and-early-benchmarks/
- Android 16 on SpacemiT: https://baylibre.com/blog/baylibre-partners-with-spacemit-to-bring-android-16-to-risc-v/
- IDC Q2 2026 smart glasses market share and forecast: https://www.idc.com/resource-center/blog/smart-glasses-growth-cools-to-35-as-meta-doubles-down-on-distribution/
- IDC Q2 2026 unit shipments (via TechNode): https://technode.com/2026/09/17/global-smart-eyewear-shipments-q2-2026/
- IDC 2025 XR market: https://www.idc.com/resource-center/press-releases/xr-market-grew-44-4-in-2025-as-smart-glasses-redefine-the-category/
- AI glasses chip landscape and BOM (Lisleapex, Jan 2026): https://www.lisleapex.com/solution-ai-smart-glasses-chip-solutions
- Ceva PentaG2 5G and LTE Cat-1 baseband IP: https://semiwiki.com/ip/ceva/310001-ceva-pentag2-5g-nr-ip-platform/
- United Micro Technology and Ceva 5G RedCap SoC: https://www.barchart.com/story/news/36043415/united-micro-technology-and-ceva-collaborate-for-5g-redcap-soc-to-accelerate-connected-vehicle-adoption
- 5G patent royalty rates (Qualcomm, Nokia, Ericsson): https://appleinsider.com/articles/18/08/22/a-5g-iphone-will-cost-apple-about-21-in-licensing-fees-to-nokia-qualcomm-and-others
- Cellular certification costs (PTCRB, carriers): https://hubble.com/community/comparisons/the-true-cost-of-cellular-iot
- Chip design cost by node: https://siliconanalysts.com/market-data/nre-design-cost
