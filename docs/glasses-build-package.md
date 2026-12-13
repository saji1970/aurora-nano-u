# Aurora glasses: build package

This is the document to start building from. It turns the [main-board design](glasses-board.md), the [packaging plan](glasses-packaging.md), the [camera system](glasses-camera.md) and the [Android OS and apps plan](glasses-software-platform.md) into a shopping list, a wiring plan, a set of sizes and an order of work.

It starts with the **proof of concept (POC)**: one to three working pairs you can wear, used to prove the display, apps, battery life and heat before anyone pays for a custom board.

All prices are late-2026 planning estimates for buying one to three of each part, not quotes. Part numbers are real parts of the right class, picked so a schematic can start, but each one must be checked against its current datasheet, stock and the design house's or SoC vendor's approved list before it is ordered in quantity.

## 1. Three ways to build the POC

The POC runs on the same Qualcomm silicon as the product. The main board is the **QCM8550**; its modem-less twin, the **QCS8550**, is sold on public development kits, so the POC uses a QCS8550 kit plus a separate 5G module. Low-end Android glasses boards (MediaTek Helio class, Quectel SC200E/SC20 class) were considered and dropped: they cannot show what the product does.

| | **Route A: tethered app POC** | **Route B: QCS8550 kit POC (recommended)** | **Route C: route B + production optics** | (Custom board, the full design) |
| --- | --- | --- | --- | --- |
| What it is | off-the-shelf display glasses on a USB-C cable to an Android phone or board that runs our launcher and apps | a Thundercomm TurboX C8550 kit (QCS8550, the product's die) in a belt pack with a power bank and a 5G M.2 module, driving a pair of micro-OLED birdbath displays, cameras, IMU, microphones and touchpad in our own 3D-printed glasses front | route B plus JBD microLED projector and waveguide evaluation kits | the [main-board design](glasses-board.md): QCM8550 with 5G on the die, 16 GB, microLED waveguides, two custom HDI boards |
| Proves | the launcher, touchpad navigation, apps, AI assistant and captions | all of route A, plus the production processor, NPU, GPU, cameras, 5G and real power and heat numbers for the SoC, worn on the head | the production display and optics: brightness, image quality, power | the product |
| Doesn't prove | form factor, battery, heat | fitting everything into the arms (the kit is a bench board, so it rides in a belt pack) | custom-board fit in the arm | — |
| Cost for one pair | **about $1.5k–4k** | **about $6k–15k** (parts $3.1k–4.6k, bench tools $2.4k–3.7k, the rest contractor time) | **about $25k–100k** | about $125k–495k for the first 10 boards, then $4.4M–12.4M NRE to production ([funding plan](glasses-funding-requirement.md)) |
| Time to first wearable | 2–4 weeks | 6–12 weeks | 3–6 months, after the optics NDAs | 9–15 months for the first boards |
| Who can do it | you, plus one Android developer | you, one Android/Qualcomm Linux engineer, one mechanical designer | as B, plus an optics engineer | a Qualcomm design house (Thundercomm, Lantronix, eInfochips, Quectel) plus the team in the funding plan |

**Recommendation:** start route A this week so app work starts at once, and order the route B kit now as the real POC. Route B puts the production chip on your head for about $6k–15k and needs no NDA: the C8550 kit is sold online. Route C adds the production optics when money allows. Apps and drivers written on route B carry straight over to the custom QCM8550 board, because the die is the same.

The full, priced bill of materials for every stage (chips, POC and custom board, with links and lead times) is in [build/aurora-build-bom.xlsx](build/aurora-build-bom.xlsx), and the staged plan with what to send to whom is in [build-plan.md](build-plan.md).

## 2. POC bill of materials

### Route A: tethered app POC

| # | Part | Example | Qty | Unit price | Where to buy |
| --- | --- | --- | --- | --- | --- |
| A1 | Display glasses with USB-C DisplayPort input (micro-OLED + birdbath optics, 1920 × 1080 per eye) | any current consumer "AR display glasses" with a USB-C video input | 1 | $300–500 | Amazon, Best Buy, the maker's store |
| A2 | Android phone with USB-C DisplayPort output and Android 14 or later (sends a second screen to the glasses) | a recent Pixel, Samsung Galaxy S or similar | 1 (you may already have one) | $0–700 | any phone store |
| A3 | Or, instead of a phone: Android single-board computer with HDMI or DP out (RK3588 class) | Radxa Rock 5B, Khadas Edge2, Orange Pi 5 | 1 | $120–250 | Radxa, Khadas, AliExpress, Amazon |
| A4 | Bluetooth touchpad or a small trackpad, as a stand-in for the temple touchpad | any Bluetooth trackpad or media remote with arrow keys | 1 | $20–60 | Amazon |
| A5 | USB-C camera module for AI-vision tests | 8–12 MP UVC camera (Arducam UVC series) | 1 | $30–70 | Arducam, Amazon |
| A6 | USB-C hub with power pass-through, cables | | 1 | $30–60 | Amazon |
| A7 | Developer computer for Android Studio (16 GB RAM or more) | you likely have one | 1 | $0 | |
| | **Route A total** | | | **about $1.5k–4k**, or under $1k with a phone you already own | |

### Route B: QCS8550 kit POC (one pair)

Prices marked ✓ were checked online in December 2026; the rest are estimates. The spreadsheet has links for each line.

| # | Part | Example part | Qty | Unit price | Where to buy |
| --- | --- | --- | --- | --- | --- |
| **Compute and 5G** | | | | | |
| B1 | QCS8550 development kit: SoM, main I/O board, power supply, 2 speakers, IMX577 12 MP camera and OV9282 global-shutter camera on flex cables; HDMI out and DisplayPort over USB-C | **Thundercomm TurboX C8550 kit** (C8550-EN). Alternative: Lantronix Open-Q 8550CS kit LOQ-8550-EVK, $1,500 ✓, no cameras | 1 | $1,599 ✓ | thundercomm.com store, sales@thundercomm.com |
| B2 | 5G Sub-6 module (stands in for the QCM8550's on-die modem) | **Quectel RM520N-GL**, M.2 | 1 | $300 ✓ | Sixfab, Waveshare |
| B3 | M.2 to USB 3 adapter, 4 antennas, SIM | Waveshare USB 3.2 Gen1 5G dongle | 1 | $70–170 | Waveshare, Amazon |
| **Display** | | | | | |
| B4 | Two micro-OLEDs, 1920 × 1080, with birdbath optics and a dual driver board fed from the kit's HDMI and DP outputs (one per eye) | 0.49 in micro-OLED birdbath module (BOE/SeeYA panels) | 1 set | $558–700 ✓ | Tindie |
| B5 | Optional: 0.39 in MIPI micro-OLEDs to drive straight from the kit's DSI later | DisplayModule DM-OLED039-694, or **Sony ECX343EN** via Framos/Macnica | 2 | $139 ✓ / $250–500 | displaymodule.com, Framos |
| **Cameras, sensors, audio, input** | | | | | |
| B6 | Camera flex extensions to bring the kit's IMX577 and OV9282 to the glasses front (keep MIPI runs under about 30 cm) | | 2 | $15–40 | Thundercomm, AliExpress |
| B7 | Head IMU for tracking (the kit's sensors are in the belt pack) | Adafruit BNO085 breakout | 1 | $20–25 | Adafruit |
| B8 | Microphones | Seeed ReSpeaker USB mic array | 1 | $40–80 | Seeed |
| B9 | Temple touchpad: controller evaluation kit and a 55 × 12 mm sensor flex | Azoteq **IQS7211A EV kit** (IQS7211E family), custom flex | 1 + 5 flex | $80–250 | Arrow, Mouser; JLCPCB flex |
| B10 | Aurora I/O carrier board: buttons, Hall fold sensor, hardware privacy LED, pogo pads, thermistors | [hardware/io-carrier](../hardware/io-carrier/README.md) rev A, 5 assembled | 1 order | $60–180 | JLCPCB (Gerbers, BOM and CPL are ready) |
| **Power** | | | | | |
| B11 | USB-C PD power bank, 100 W or more, and PD-to-DC trigger cables for the kit | | 1 | $96–180 | Amazon |
| B12 | Small LiPo cells for the head unit if the displays and IMU are not powered over USB | 501045 class with protection | 2 | $6–12 | Adafruit |
| **Mechanical and wiring** | | | | | |
| B13 | 3D-printed glasses front and arms, three iterations, and a belt-pack box for the kit | SLA or MJF | 3 + 1 | $60–250 a set | JLC3DP, PCBWay |
| B14 | Hinges, screws, graphite sheet, foam, adhesives; USB-C DP cables and a hub | | 1 set | $70–160 | AliExpress, Amazon |
| | **Route B parts** | | | **about $3.1k–4.6k** | |
| | **Bench tools (shared with the chip work)** | PPK2 ($107 ✓), Rigol DHO804 (€389 net ✓), logic analyser, bench supply, multimeter, thermal camera, soldering and hot-air stations, microscope | | **about $2.4k–3.7k** | Digi-Key, Batronix, Amazon |

The kit runs Qualcomm Linux or Android from Thundercomm's SDK, so there is no BSP to negotiate. The kit's own GNSS, Wi-Fi 7 and Bluetooth stay in the belt pack; the I/O carrier's 24-pin connector was drawn for an ODM board, so map J1 to the kit's expansion header before ordering it.

**Battery reality check.** Off-the-shelf cells that fit the 46 × 10 × 6 mm space in the [packaging plan](glasses-packaging.md) hold about 200–300 mAh (0.75–1.1 Wh) each, not the 350–400 mAh assumed in the board doc. The production target needs a custom high-density cell (ATL, Sunwoda, Grepow), which takes 3–6 months of tooling. Route B measures the SoC's real power draw with the PPK2, which sets the cell size.

### Route C: production optics on top of route B

| # | Part | Example | Price | Where |
| --- | --- | --- | --- | --- |
| C1 | Everything in route B | | about $6k–15k | as route B |
| C2 | Full-color microLED projector evaluation kit | JBD Hummingbird-series projector dev kit | $5k–20k | JBD, after an NDA |
| C3 | Waveguide evaluation kit | Vuzix, Lumus, Dispelix, DigiLens | $5k–30k | the waveguide maker, after an NDA |
| C4 | Optics integration engineering (mounting, alignment, driver bring-up from the kit's DSI) | contract optics engineer | $10k–40k | |
| | **Route C total** | | **about $25k–100k** | |

No public QCM8550 module with 5G exists, so the POC proves the processor, display and software on the QCS8550 and tests 5G on the separate module. The custom board in section 3 puts the QCM8550 itself on our own HDI board through a Qualcomm design house.

## 3. Production parts list (the custom board)

The parts the EVT board would use, filling in the [board design](glasses-board.md). The SoC, PMIC, memory, storage and RF parts come from the QCM8550 reference design's validated list; their exact part numbers are under NDA.

| Block | Part | Interface | Rail | Notes |
| --- | --- | --- | --- | --- |
| SoC | **Qualcomm QCM8550** (5G modem on the die), 15.6 × 14.0 mm | — | PMIC rails | XR2 Gen 2 or AR1+ Gen 1 stay as alternatives if POC heat measurements fail |
| PMIC set | **PMK8550** (clocks, RTC, power key), **PM8550** (main), **PM8550VS** ×2–4 and **PM8550VE** (CPU, GPU, memory bucks), **PMR735D** (5G RF), **PM8010** (camera LDOs) | SPMI | VBAT | count and placement from the reference design |
| Memory | LPDDR5X-8400 PoP, 8 or 16 GB (16 GB is the maximum) | on package | PMIC | Qualcomm-validated Micron, Samsung or SK hynix part |
| Storage | UFS 4.0, 128–256 GB | UFS 2-lane | 2.5 V / 1.2 V | validated list |
| 5G RF (5G version) | SDR735-class transceiver + Qualcomm RF front-end modules, sub-6 GHz only | modem I/Q + RFFE from the SoC | PMR735D | no separate modem chip; for the phone-paired version use the QCS8550 and leave these off |
| Wi-Fi 7 + BT 5.3 | Qualcomm FastConnect 7800 | PCIe + UART | PMIC | |
| GNSS | SoC's own GNSS engine + Infineon **BGA524N6** LNA, L1/L5 antenna | RF | 1.8 V | u-blox MIA-M10Q over UART if the SoC lacks GNSS |
| IMU | ST **LSM6DSV16X** or Bosch **BMI270** | I3C/I2C + 2 interrupts | 1.8 V | on the main board, near the hinge |
| Magnetometer | Memsic **MMC5603NJ** or Bosch **BMM350** | I2C | 1.8 V | keep 10 mm or more from speaker magnets and the battery |
| Barometer | Bosch **BMP585** | I2C/I3C | 1.8 V | needs a vent hole with a waterproof membrane |
| Light + proximity (wear) | ams **TMD2635** or Vishay **VCNL4040** | I2C + interrupt | 1.8 V / 3.3 V | proximity faces the temple |
| Touchpad controller | Azoteq **IQS7211E** | I2C + RDY interrupt | 1.8–3.3 V | sensor pattern on the outer arm flex |
| Audio codec | the SoC vendor's SoundWire codec (WCD938x class) | SoundWire | PMIC | from the reference design |
| Speaker amps | Cirrus **CS35L41** or the reference design's smart amp | SoundWire/I2S + I2C | VBAT | |
| Microphones | 3 × Infineon **IM69D130** | PDM | 1.8 V | two front for beam-forming, one near the mouth |
| Cameras | Sony **IMX681** 12 MP (4-lane CSI) and OmniVision **OV9282** (1–2 lane CSI) | MIPI CSI-2 + I2C (CCI) | 2.8 / 1.8 / 1.1 V | see [camera doc](glasses-camera.md) |
| Privacy LED | white LED fed from the camera rail through TI **TPS22916** | — | camera rail | hardware rule, no software control |
| Displays | JBD microLED projector per eye, with its driver | MIPI DSI, one link per eye | per panel datasheet | micro-OLED (Sony ECX343EN) is the fallback |
| Charger | TI **BQ25620** (I2C, up to 3.5 A) or the reference design's charger | I2C + interrupt | VBUS 5–9 V | set to 1.4 A for the 50% in 15 min target |
| Fuel gauge | TI **BQ27427** | I2C | VBAT | one per pack, cells in parallel |
| Cell protection | TI **BQ2970** family | — | per cell | one per cell |
| Buttons | 4 × C&K **KMR2** | GPIO, power key to PMIC | 1.8 V | power, shutter, volume up and down |
| Fold / case sensor | TI **DRV5032** | GPIO interrupt | 1.8 V | |
| Thermistors | 2–4 × Murata **NCP03XH103** | PMIC ADC | — | skin side of each arm, SoC, battery |
| Antennas | Ignion or Taoglas chip antennas, or custom LDS in the frame | coax / matching | — | 5G, Wi-Fi/BT, GNSS |

## 4. Connections (schematic starting point)

### Buses

| Bus | Devices | Notes |
| --- | --- | --- |
| I3C/I2C bus 1, 1.8 V (sensors) | IMU (0x6A/0x6B), magnetometer (MMC5603 0x30), barometer (BMP585 0x46/0x47), light + proximity (TMD2635 0x39 or VCNL4040 0x60) | on the SoC's low-power sensor island so sensors run while the CPU sleeps; check each address in its datasheet |
| I2C bus 2, 1.8 V (input) | touchpad controller (IQS7211E 0x56) | RDY interrupt to a wake-capable GPIO |
| I2C bus 3, 1.8 V (power) | charger (BQ25620 0x6B), fuel gauge (BQ27427 0x55) | separate bus, so a stuck sensor cannot block charging |
| CCI (camera I2C) | IMX681, OV9282 | the SoC's dedicated camera control buses |
| MIPI CSI-2 | CSI0 4-lane: IMX681 (right hinge flex); CSI1 1–2 lanes: OV9282 (frame flex) | 2 spare lanes on the frame flex for eye tracking later |
| MIPI DSI | DSI0: right display; DSI1: left display (frame flex) | 4-lane each, impedance-controlled 100 Ω pairs |
| SoundWire | codec, speaker amps | |
| PDM | 3 microphones | |
| PCIe | modem (5G version), Wi-Fi | |
| UART | Bluetooth; debug console on test pads; GNSS module if discrete | |
| USB 2.0 | pogo pins (data for flashing and adb) | the pogo connector carries VBUS, GND, D+, D− |
| SPMI | PMIC(s) | |

### GPIOs and interrupts

| Signal | From | To | Notes |
| --- | --- | --- | --- |
| PWR_KEY | power button | PMIC power key input | long press on and off; very long press = hard reset |
| CAM_KEY, VOL_UP, VOL_DN | buttons | SoC GPIOs with pull-ups | handled as Android key events |
| IMU_INT1, IMU_INT2 | IMU | sensor-island GPIOs | wake on motion, tap |
| PROX_INT | proximity sensor | GPIO | on-head detection |
| TP_RDY | touchpad controller | GPIO | |
| HALL_INT | DRV5032 | GPIO | folded / in case |
| CHG_INT | charger | GPIO | |
| CAM_PWR_EN | SoC GPIO | TPS22916 enable | the LED is wired to the switched output |
| LED_SENSE | photodiode beside the LED | SoC ADC | covered-LED check |
| CAM_RST, TRK_RST | SoC GPIOs | camera reset pins | |
| DISP_RST_L, DISP_RST_R | SoC GPIOs | display reset pins | |

### Power rails

| Rail | Source | Feeds |
| --- | --- | --- |
| VBUS 5–9 V | pogo pins | charger only |
| VBAT 3.0–4.4 V | two cells in parallel, each with its protection IC | charger output, PMIC, speaker amps, display boost |
| 1.8 V IO | PMIC | sensors, touch, buttons, IO |
| SoC (with modem), memory and 5G RF rails | PM8550 set, PMR735D for RF | as the reference design |
| Camera rails 2.8 / 1.8 / 1.1 V | PMIC LDOs through TPS22916 | IMX681 and the privacy LED |
| Display rails | PMIC or a small boost per panel | per panel datasheet |

## 5. Mechanical sizes

| Item | Size | Source |
| --- | --- | --- |
| Front frame width | 140 mm | [packaging plan](glasses-packaging.md) |
| Arm length, height at the hinge, thickness | 145 mm, 16 mm, 6–7 mm | packaging plan |
| Main board (right arm) | 60 × 13 mm, both sides, 0.8 mm 10–12 layer HDI | packaging plan |
| Radio board (left arm) | 60 × 13 mm | packaging plan |
| QCS8550 kit (route B) | bench board, carried in a belt pack; only displays, cameras, IMU, microphones, touchpad and the I/O carrier sit in the glasses | Thundercomm C8550 kit |
| Battery space per arm | 46 × 10 × 6 mm | packaging plan |
| Projector per end piece | about 6 × 6 × 10 mm (microLED); about 12 × 10 × 8 mm for a 0.39 in micro-OLED with birdbath, so the POC end pieces are bigger | |
| RGB camera module | about 7 × 7 × 5 mm; end piece at least 9 mm tall | [camera doc](glasses-camera.md) |
| Tracking camera | about 5 × 5 × 4 mm | camera doc |
| Touchpad | about 55 × 12 mm, outer face of the right arm | packaging plan |
| Buttons | power on the underside of the right arm near the hinge; camera shutter on top of the right arm; volume on top of the left arm | this doc |
| GNSS antenna | top of the left arm, facing the sky, away from the battery | this doc |
| Barometer vent | 0.5 mm hole under the left arm with a waterproof membrane | this doc |
| Magnetometer | left arm, at least 10 mm from the speaker and battery | this doc |
| Pogo pins | underside of the right arm, 2–4 pins at 2.5 mm pitch | packaging plan |
| Target weight | POC 80–100 g; product 65–85 g | packaging plan |

Start the CAD in any tool (Fusion, Onshape, SolidWorks) from these numbers, with the real panel, camera and cell outlines from their datasheets dropped in. Print the first frame within two weeks of the kit arriving.

## 6. OS and apps: how to start building

### Which OS on which route

| Route | OS | Where it comes from |
| --- | --- | --- |
| A | the phone's or board's own Android 14+; our launcher runs as an app on the glasses' screen (second display) | nothing to build |
| B | Android or Qualcomm Linux from the C8550 kit's SDK (Qualcomm kernel and drivers), with our launcher as the home app | Thundercomm's SDK and source download |
| C and product | AOSP on Qualcomm's BSP, our launcher and system UI; Android XR if Google accepts us ([software plan](glasses-software-platform.md#which-android)) | Qualcomm through the design house |

### Bring-up on the QCS8550 kit (route B)

1. **Get the source.** Register on Thundercomm's developer site for the C8550 SDK (kernel source, device tree, vendor HALs, AOSP or Qualcomm Linux manifest and build guide). Check you can rebuild and reflash the stock image before changing anything.
2. **Set up the build machine.** Ubuntu LTS, 64 GB RAM, about 400 GB per tree. `repo init` with the kit's manifest, `repo sync`, then `source build/envsetup.sh`, `lunch <kit target>`, `m`. Flash with Qualcomm's QDL/PCAT tool or `fastboot`.
3. **Boot and console.** Confirm the UART console and `adb` over USB before touching anything else.
4. **Displays.** Drive one eye from HDMI and one from DisplayPort over USB-C through the micro-OLED driver board; check both eyes show, then set a fixed landscape density so apps lay out for a small window. Moving to the kit's MIPI DSI with a panel driver comes later.
5. **Input.** Map the touchpad controller to Android key events (swipe = DPAD left/right/up/down, tap = DPAD_CENTER, two-finger tap = BACK), and the buttons to POWER, CAMERA, VOLUME_UP, VOLUME_DOWN in the key layout file.
6. **Cameras.** The kit's IMX577 and OV9282 already have drivers; move them to the glasses front on flex extensions, check image quality at that length, then wire the privacy LED to the camera rail and check it lights on every capture.
7. **Sensors, 5G and GPS.** Bring up the head IMU, the RM520N-GL 5G module over USB (QMI/MBIM), and the kit's GNSS; test with a sensor app, a speed test and a GPS app outdoors.
8. **Power.** Measure the SoC's draw in each app with the PPK2 on the kit's input, and the head unit's draw separately; these numbers size the custom cells.
9. **Our layer.** Install the Aurora launcher as the default home app, the glasses dark theme, and the first launch apps. Build them into the system image once they are stable.
10. **Measure.** Battery life and arm temperature for each launch-app scenario with the PPK2 and thermal camera. These numbers decide the production SoC and battery.

### The apps

The order to build the ten [launch apps](glasses-software-platform.md#launch-apps), so each step is useful on its own:

| Step | Apps | Needs |
| --- | --- | --- |
| 1 | **Aurora launcher** (home cards, touchpad focus navigation, dark see-through theme) | route A hardware; the [starter project](../apps/aurora-launcher/README.md) in this repo |
| 2 | Notifications, Teleprompter and notes | launcher |
| 3 | Camera with the privacy-LED rule | route B board |
| 4 | Aurora Assistant (voice + "what am I looking at?") | camera, a cloud AI API, on-device wake word |
| 5 | Live captions and translation | microphones, speech model |
| 6 | Navigation | GNSS, magnetometer, a maps SDK (Mapbox or HERE) |
| 7 | Calls, music, visual description, remote assist | the above |
| 8 | Companion phone app with the Aurora Store | Android first, iOS later |

The [starter launcher](../apps/aurora-launcher/README.md) is a plain Android app (Kotlin, Jetpack Compose) with the glasses rules built in: black background (transparent on the lenses), large bright text, cards you move between with a touchpad or arrow keys, and a 640 × 480 landscape layout. It runs on the Android emulator, on a phone sending a second screen to display glasses (route A), and on the QCS8550 kit (route B).

## 7. Build plan

| Phase | Weeks | What you do | Exit test |
| --- | --- | --- | --- |
| 0. Start | 0–2 | Order route A parts and the route B kit, 5G module and displays; open the starter launcher in Android Studio | launcher on the display glasses; kit ordered |
| 1. Apps on route A | 2–8 | Launcher, notifications, notes, assistant using the phone's camera | five people can use the launcher with a touchpad without help |
| 2. Route B bench | 2–8 | Build the kit's SDK yourself; bring up both eyes, cameras, IMU, 5G and GPS on the bench (steps 1–8 above); order the I/O carrier from JLCPCB | both eyes, cameras, sensors, 5G and GPS working on the bench |
| 3. Frame | 6–10 | CAD the POC glasses front and arms around the displays, cameras, IMU and I/O carrier, plus the belt-pack box for the kit; print three iterations | the glasses fit and fold; head unit under 100 g |
| 4. Wearable POC | 10–14 | Assemble the pair with the kit in the belt pack; move the apps across; measure SoC power, heat and weight | a demo video of the apps on the head; measured SoC watts per app |
| 5. Decide | 14–16 | Use the measurements to answer the [open questions](glasses-board.md#open-questions); approach Qualcomm design houses for the custom QCM8550 board, and investors, with the POC | 5G or phone-paired, memory size, battery and design house decided |

Things to ask the Qualcomm design houses (Thundercomm, Lantronix, eInfochips, Quectel) when the POC works: access to the QCM8550 reference design and its NDA, a quote for schematic, 10–12 layer HDI layout and BSP bring-up, their EMS for the first 10 boards, and Qualcomm SoC supply.

## What only you can decide or do

- Pick route A, B or both, and the budget for the POC.
- Order the QCS8550 kit, and later choose the design house and sign the Qualcomm NDA.
- Hire or contract the Android/BSP engineer and the mechanical designer for phase 2–4.
- Open the Qualcomm and Google Android XR conversations when the POC works.
