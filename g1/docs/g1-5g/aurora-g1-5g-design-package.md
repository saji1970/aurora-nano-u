# Aurora G1-5G smart-glasses chip: design package for a chip design partner

Prepared for Saji Pillai, Aurora project · 24 December 2026 · Package version 1.0

## 1. Read this first

**What this is.** The design package for the Aurora G1-5G: one chip that runs a pair of smart glasses with a 5G modem inside. It is written for a chip design-services company, which can use it to judge the project, propose licensed blocks and prepare a quote.

**What this is not.** It is not a set of files a factory can manufacture. A factory (TSMC, for example) needs a finished layout, called GDSII. Nobody can draw that layout until the licensed blocks are chosen and the factory's private design kit is signed for. The design partner does that work with us.

### Status of each part

| Status | Blocks | What a partner receives |
| --- | --- | --- |
| **Designed, tested in simulation** | R1 system processor, bus, timer, interrupt controller, console, audio front end, one AI engine, 5G cell-search receiver, plug-in slots for the GPU and the 5G baseband | Verilog source, tests, firmware, a Linux 6.8 boot log |
| **Specified only** | Application processors, on-chip network, memory controller, camera and display controllers, security block, 16-engine AI array | Requirements in this document. Open-source starting points are named. |
| **Must be licensed** | 5G baseband and protocol software, 5G radio chip, GPU, camera processor, video codec, memory/camera/display/USB/storage interface circuits | Requirements and candidate suppliers |
| **Comes with the factory** | Standard cells, memories, clock generators, sensors, pads | From the partner under the factory's agreement |

Almost all of this chip is still to be designed or licensed: the tested logic is about 0.013 mm² of a chip of about 40 mm², plus small memories. Nothing in this package has been made in silicon or run on an FPGA board.

## 2. What the product has to do

The glasses are for commercial users such as police and security teams. The wearer sees what nearby cameras and drones see, scans a perimeter, and stays linked to a command centre.

### How the 360° view works

The command-centre server does the heavy work. It collects the camera and drone feeds, joins them into one surround picture and a map, and sends each wearer only the part they are looking at. The glasses decode a few streams, draw them over the real view, and send their own camera back. Joining dozens of raw feeds on the glasses would need far more power and radio capacity than glasses have.

### Requirements

| # | Requirement | Value | Block that meets it |
| --- | --- | --- | --- |
| R1 | Live views shown at once | 4 × 1080p at 30 frames/s, or 1 × 4K | Video codec: 4 streams at the same time |
| R2 | Send own camera | 1 × 1080p at 30 frames/s while R1 runs | Codec encodes and decodes at once |
| R3 | Radio load for R1 + R2 | about 18 Mbit/s down, 6 Mbit/s up | 5G RedCap |
| R4 | Glass-to-glass delay on chip | under 80 ms, decode to display under 25 ms | Codec, display engine |
| R5 | Overlay locked to head motion | sensor to display under 20 ms | Sensor hub, display engine |
| R6 | On-device AI | detect people, vehicles and hazards at 15 frames/s; wake word; short voice commands | AI array |
| R7 | Priority on the network | mission-critical voice and video priority classes (5QI 65, 67, 69) [4] and network slicing | 5G protocol software |
| R8 | Works when 5G drops | LTE fallback, and Wi-Fi | 5G baseband, Wi-Fi chip |
| R9 | Evidence and privacy | secure boot, encrypted storage, signed video, recording light wired to camera power | Security block, hardware |
| R10 | Heat | 1.5 W sustained for the chip, 2.5 W for 60 s | All; see the power budget |

R3 assumes 4 Mbit/s for each 1080p stream in H.265, plus 2 Mbit/s for map, voice and data each way. The delay, AI and heat figures are our design targets.

### Why RedCap 5G and not full 5G

RedCap is the 5G version made for wearables. It uses 20 MHz of spectrum and one receive antenna, and it needs roughly 65% less modem hardware than standard 5G [1].

| 5G RedCap, one antenna | Down | Up | Covers R3? |
| --- | --- | --- | --- |
| Paired spectrum (FDD) | about 85 Mbit/s peak | about 90 Mbit/s peak | Yes |
| Shared spectrum (TDD, 3:1) | about 60 Mbit/s peak | about 20 Mbit/s peak | Yes, but upload has the least room |

These are peak rates from a published study [1]. At the edge of a cell the wearer may get a tenth of that, so the software must drop to two views or lower resolution. We ask partners to quote full 5G as a separate line if a customer needs more.

## 3. The chip

### Overview

| Item | Value |
| --- | --- |
| Function | Processor, graphics, AI, camera, display, security and 5G in one chip |
| Process | 6 nm class (TSMC N6 or equal) |
| Die | about 40 mm² (8 × 5 mm). Estimate, range 35 to 47 mm² |
| Package | about 12 × 12 mm, 0.4 mm ball pitch, memory stacked on top |
| Memory | 16 GB LPDDR5X-8533, 64-bit |
| 5G | 3GPP Release 17/18 RedCap, sub-7 GHz, LTE Cat 4 fallback; radio on a separate die |
| Operating system | Linux, then Android for RISC-V |
| Temperature | −20 to 60 °C ambient, 105 °C junction limit |

![Floorplan. Block sizes are illustrative, not a layout.](floorplan.jpg)

### Block diagram

```
              5G antennas                                        16 GB LPDDR5X (on top)
                  |                                                       |
        power amps, filters                                       memory PHY [L]
                  |                                                       |
          5G radio die [L]                                       memory controller [S]
                  | sample link                                           |
 +----------------|------------------- Aurora G1-5G --------------------- | -----------+
 |   +------------v--------------+     on-chip network [S]                |            |
 |   | MODEM SUBSYSTEM           |<===================================================>|
 |   |  cell-search receiver [T] |     |         |         |        |        |         |
 |   |  baseband slot        [T] |  CPU 2 big  GPU [L]  AI 16x   camera   video codec  |
 |   |  RedCap baseband      [L] |  + 4 small  in slot  engines  proc.    4 streams    |
 |   |  protocol software    [L] |  [S, open]  [T]      [T: 1]   [L]      [L]          |
 |   +---------------------------+                                                     |
 |   SYSTEM ISLAND (always on)                                    display engine [S]   |
 |    R1 processor [T]  timer, interrupts, console, audio [T]     2 x DSI [S] + PHY [L]|
 |    security block, OpenTitan [S, open]     sensor hub on R1 [S]                     |
 |   camera, USB, storage, PCIe interfaces [L]        clocks, memories, pads [F]       |
 +-------------------------------------------------------------------------------------+
   [T] designed and tested in simulation   [S] specified   [L] licensed   [F] factory
```

### Block list

| Block | Requirement | Source | Area at 6 nm (estimate) |
| --- | --- | --- | --- |
| Main processors | 2 fast + 4 small RISC-V, RVA23, 2.0 to 2.5 GHz | Open: XiangShan, CVA6 | 6 mm² with caches |
| Graphics | Vulkan 1.3 on Android, two 1080p displays | Licensed: Imagination, VeriSilicon, Think Silicon | 3.5 mm² |
| AI array | 16 engines × 512 multipliers at 1 GHz = 16 TOPS, 8 MB memory | Ours | 5 mm² |
| Camera processor | 12 MP main + tracking camera, low light | Licensed: VeriSilicon class | 2.5 mm² |
| Video codec | H.264/H.265; R1 and R2 at the same time | Licensed: Chips&Media, Allegro DVT, VeriSilicon | 1.5 mm² |
| Display engine | 2 × 1080p, lens correction, late motion correction | Ours or licensed | 1 mm² |
| Memory system | controller, PHY, 2 MB system cache, network | Ours + licensed PHY | 6 mm² |
| Security | secure boot, keys, AES/SHA/ECC, lifecycle control | Open: OpenTitan | 1 mm² |
| System island | R1 core, audio, sensors, power control | Ours, tested | 0.5 mm² |
| Camera, display, USB, storage, PCIe interfaces | see signal list | Licensed | 3 mm² |
| **5G modem** | section 4 | Ours + licensed | **10 mm²** |
| **Total** | | | **40 mm²** |

## 4. The 5G modem

### What is inside, and who supplies it

| Part | Job | Supply |
| --- | --- | --- |
| Cell-search receiver | Finds a 5G cell, measures its frequency offset, reads its broadcast message | **Ours. Designed and tested in simulation** |
| Baseband slot | Power, clock, reset and message queues between the chip and the baseband | **Ours. Designed and tested in simulation** |
| RedCap baseband | All data and control channels, both directions, error correction, retransmission, LTE | Licensed (Sequans RedCap L1 [2], or Ceva [3]) |
| Protocol software | MAC, RLC, PDCP, SDAP, RRC, NAS, voice over 5G | Licensed (Sequans L2/L3, or a stack vendor) |
| Radio transceiver | Turns radio waves into samples and back | Licensed design on its own 22 nm die, or a bought chip |
| Power amplifiers, filters, antennas | Outside the chip | Qorvo, Skyworks, Murata class |

A working 5G modem is a very large engineering project on its own. The part we built is the first step every 5G device takes when it switches on. By size it is well under 1% of a full modem. A licensed baseband brings its own cell search, so ours has two uses: it can watch for coverage at low power while the main modem sleeps, and it lets our software and slot be tested before a licence is signed.

### How our receiver works

1. A filter halves the sample rate from 7.68 to 3.84 million samples per second.
2. A correlator compares the signal with the three standard 5G sync patterns at every position [5]. It uses only adders, which keeps it small.
3. On a match, the last 2,048 samples are frozen in memory, and the phase between the two halves of the pattern gives the frequency error.
4. A Fourier-transform engine corrects that error and separates the 240 subcarriers.
5. A second engine tests all 336 secondary patterns and returns the cell's identity (0 to 1007).
6. Firmware on the R1 processor decodes the broadcast message and checks its 24-bit checksum.

### Test results

The test signals come from py3gpp, a separate open-source implementation of the 3GPP standard, so the receiver is not checked against its own work. The two polar-code tables, which both sides share, match a third implementation (NVIDIA Sionna).

| Test | Signal | Result |
| --- | --- | --- |
| strong | 20 dB | Correct cell and message |
| offset | 10 dB, 3.5 kHz frequency error | Correct cell and message |
| street | 8 dB, echoes to 1.2 µs, −2.2 kHz | Correct cell and message |
| weak | 0 dB, echoes, 1.2 kHz | Correct cell and message |
| no cell | Data traffic only | Correctly reports no cell |

100 random cells, from a single broadcast block each:

| Signal over noise | +10 dB | +3 dB | 0 dB | −3 dB | −6 dB |
| --- | --- | --- | --- | --- | --- |
| Decoded correctly | 20 of 20 | 20 of 20 | 18 of 20 | 6 of 20 | 1 of 20 |

No wrong cell was ever reported as good. Commercial modems keep working below −6 dB by adding up repeated blocks. Ours does not do that yet.

**Limits today:** 30 kHz subcarrier spacing and 8 beam positions only (used around 3 to 6 GHz, for example band n78). Computer-made signals only, never a real antenna. Receive only.

### Requirements for the licensed baseband

| Item | Requirement |
| --- | --- |
| Standard | 3GPP Release 17 RedCap or later, FR1, standalone mode; LTE Cat 4 fallback |
| Bands | Set by the launch customer. Starting list: n1, n3, n28, n41, n77, n78 plus LTE B1, B3, B8, B28, B40, B41. For US public safety add n14/B14 |
| Antennas | 1 transmit, 2 receive |
| Rates | 85/90 Mbit/s or better (FDD), 60/20 Mbit/s or better (TDD) |
| Services | Voice over 5G and LTE, network slicing, 5QI 65/67/69, multimedia priority access, eSIM |
| Power | under 450 mW at 20 Mbit/s down and 6 up, without the power amplifier; under 3 mW idle paging average |
| Host interface | One AXI4 master (128-bit) to memory, message queue and interrupt as in `g1_baseband_slot.v` |
| Delivery | RTL or hard macro, layer-1 software, protocol stack source or library, FPGA image, 3GPP test evidence, GCF/PTCRB support |

### Baseband slot contract

| Offset (base `0x4200_8000`) | Register | Use |
| --- | --- | --- |
| 0x00 | ID | reads "BBS0" |
| 0x04 | STATUS | present, power good, running |
| 0x08 | PWR | power request, clock enable, reset release, isolation |
| 0x10 / 0x18 | TX / RX | message queues, 8 deep each way |
| 0x14 | LEVELS | messages waiting |

Power-up order: request power, wait for power good, enable the clock, remove isolation, release reset. The self test runs this sequence.

## 5. Clocks, power and pins

### Clock plan

| Clock | Frequency | Used by |
| --- | --- | --- |
| Crystal / sleep | 38.4 MHz / 32.768 kHz | All clock generators / always-on timer |
| System and modem receiver | 122.88 MHz (16 × 7.68 MHz) | System island, cell search |
| Baseband | 245 to 491 MHz, set by the licensee | RedCap baseband |
| Network | 800 MHz | On-chip network, codec, camera, display |
| AI | 1.0 GHz | AI array |
| Processors | up to 2.5 GHz | Main processors |
| Memory | 1,066 MHz controller, 8,533 MT/s pins | LPDDR5X |

The current source code uses one clock. Crossings between clocks are specified here but not yet designed. `constraints/aurora_g1_soc.sdc` holds the timing targets for the tested part.

### Power domains

| Domain | Voltage (nominal) | Can switch off? |
| --- | --- | --- |
| Always on: R1, timer, audio, sensors, cell search | 0.60 V | No |
| Main processors, fast / small | 0.55 to 0.95 V | Yes, each cluster |
| Graphics | 0.55 to 0.85 V | Yes |
| AI array | 0.55 to 0.80 V | Yes, in groups of 4 engines |
| Camera and video | 0.65 V | Yes |
| 5G baseband | 0.65 V | Yes, through the slot |
| Memory and network | 0.65 V | Retention only |

### Power budget (targets)

| Use | Chip total | Of which 5G |
| --- | --- | --- |
| Waiting, connected to the network | 15 mW | 3 mW |
| Voice call and overlay | 450 mW | 200 mW |
| **Patrol: 4 live views, own camera, AI** | **1,500 mW** | **450 mW** |
| Peak, 60 s | 2,500 mW | 450 mW |

These are targets for partners to confirm. The 5G power amplifier adds up to about 1 W outside the chip while transmitting at full power, so cell-edge upload is the hardest heat case for the glasses.

### Pins

The draft has 189 signal balls and 240 supply and ground balls (429 in total), plus the memory lands on top. Every signal is in `docs/g1-5g/aurora-g1-5g-signals.csv`.

## 6. Evidence from the tested part

| Check | Result |
| --- | --- |
| Self test (processor, interrupts, audio, AI engine, GPU slot, modem) | Pass |
| Linux 6.8 boot with the modem on the bus | Pass, reaches the shell and runs the AI engine |
| 5G receiver, 5 named cases and 100 random cells | Results in section 4 |
| Timing constraint file | Loads without errors in OpenROAD |

### Measured size and speed

We ran the tested source code through logic synthesis with two public cell libraries at their slow corner. ASAP7 is an academic 7 nm-class library, useful as a guide to 6 nm but not manufacturable. IHP SG13G2 is a real 130 nm process.

| Block | 7 nm-class cells (ASAP7) | 130 nm cells (IHP) |
| --- | --- | --- |
| 5G cell-search receiver | 0.0076 mm² | 1.09 mm² |
| 5G baseband slot | 0.0005 mm² | 0.05 mm² |
| R1 processor | 0.0023 mm² | 0.20 mm² |
| One small AI engine and its bus logic | 0.0013 mm² | 0.10 mm² |
| Audio, interrupts, timer, console, bus, other | 0.0013 mm² | 0.13 mm² |
| **All tested logic** | **0.0129 mm²** | **1.58 mm²** |
| Slowest path inside any block | 5.0 ns (target: 8.1 ns) | 19 ns (misses the target) |

Figures are cell area before layout, without memories of 32 words or more. Speeds are estimates before wiring, and paths that cross between blocks were not measured. A real layout is larger and slower. The receiver needs 53.8 MHz or more in its present form.

### Work still to do

| Work | Size |
| --- | --- |
| Put the tested part on an FPGA board | 2 to 4 weeks, about $300 |
| On-chip network, memory access engine, clock crossings, test logic (scan, memory self-test) | 4 to 6 months, 3 to 4 engineers |
| 64-bit processors and security block, Linux with memory protection | 4 to 6 months, 2 to 3 engineers |
| Connect the 5G receiver to a real radio | 1 to 2 months, a software-defined radio (about $300 and up) |
| Full verification, licensed blocks, layout, sign-off | The main programme, with the partner |

## 7. Request for quote

We ask for a written response to these points.

**Options to price**

| Option | Scope |
| --- | --- |
| A | G1-5G as specified: RedCap baseband on the die, radio on a second die in the package or beside it |
| B | G1 without the modem, plus an off-the-shelf RedCap modem chip on the board |
| C | Paid feasibility study only: architecture review, licence list, die and power estimate, firm quote for A and B |

**Questions**

1. Which option do you recommend, and which would you decline?
2. What do you charge for option C, how long does it take, and what do we own at the end?
3. Which process do you propose, and what would 12 nm or 22 nm change in cost, size and heat?
4. Which licensed blocks can you supply yourself? Give fees, per-chip royalties and whether each is proven in silicon on that process.
5. For 5G: which baseband, protocol software and radio, in which devices are they certified today, and who carries out GCF, PTCRB and operator approval?
6. Which of our blocks would you reuse, and what must change in them?
7. What are the one-time costs, split into engineering, licences, masks, package, test and certification?
8. What is the price per chip at 10,000, 100,000 and 1 million units, and the minimum order?
9. What is the schedule from contract to first samples and to production?
10. What do you need from us: team, deposits, company form, export-control papers?

**What we supply:** this document, the Verilog source, tests and firmware, the signal list and timing constraints. **What the partner supplies:** licensed blocks, factory access, verification, layout, sign-off, package, test and production.

## 8. Files

| Folder | Contents |
| --- | --- |
| `g1/rtl` | Verilog source; `rtl/modem` is the 5G part, `aurora_g1_soc.v` is the top level |
| `g1/sim`, `g1/sw`, `g1/scripts` | Simulator, firmware, self tests, Linux setup, 5G test signals |
| `g1/constraints`, `g1/syn` | Timing targets; script that produced the area table |
| `g1/docs` | Linux boot log |
| `g1/docs/g1-5g` | This document, signal list, test log |
| `rtl` | The AI engine source |

To repeat the tests on Ubuntu: install `verilator gcc-riscv64-unknown-elf`, run `pip install numpy py3gpp`, then in `g1` run `make test` and `make cell`.

**Licence:** no open-source licence is attached. The source is Aurora's. py3gpp is a test tool under the AGPL and is not included in the chip or this package.

## Sources

1. RedCap rates and complexity: [arXiv 2203.05634](https://arxiv.org/pdf/2203.05634)
2. Sequans, Silicon and Software IP: [sequans.com/IP](https://www.sequans.com/IP)
3. Ceva PentaG: [semiwiki.com](https://semiwiki.com/ip/ceva/310001-ceva-pentag2-5g-nr-ip-platform/)
4. 5G priority classes for public safety: [arXiv 2103.02434](https://arxiv.org/pdf/2103.02434)
5. 5G cell search, broadcast channel and polar code: 3GPP TS 38.211, 38.212, 38.213, 38.331
