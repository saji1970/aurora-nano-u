"""Build docs/build/aurora-build-bom.xlsx: the full bill of materials and the
"what to send to whom" table for building the Aurora chips and glasses boards.

Run: python scripts/build_bom/make_bom.py [output.xlsx]
Then recalculate the formulas (LibreOffice or Excel) before reading totals.
"""
import sys
from openpyxl import Workbook
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter

V = "Verified online 2026-12"
E = "Estimate"
Q = "Quote needed (estimate shown)"

S1A = "1A G1 SoC on FPGA"
S1B = "1B Aurora-Nano-U test chip"
S2 = "2 POC glasses (QCS8550 kit)"
S3 = "3 Custom QCM8550 board"
ST = "Tools and bench (shared)"
STAGES = [S1A, S1B, S2, S3, ST]

# (stage, required?, category, item, manufacturer, part number, qty, supplier,
#  unit low, unit high, lead time, price basis, link, notes)
R, O = "Required", "Optional"
ROWS = [
    # ---------------- Stage 1A: G1 on FPGA ----------------
    (S1A, R, "FPGA board", "Arty A7-100T FPGA board (XC7A100T, 256 MB DDR3)", "Digilent", "410-319-1", 1, "Digi-Key",
     322, 322, "In stock; 4 wk standard", V, "https://www.digikey.com/en/products/detail/digilent-inc/410-319-1/9445912",
     "Target board of g1/fpga/arty-a7. Rev 0 maps to ~5.6k LUTs."),
    (S1A, R, "Cables", "Micro-USB data cable (JTAG + UART)", "any", "-", 1, "Amazon / Digi-Key",
     6, 10, "1 wk", E, "", "Not included with the Arty."),
    (S1A, R, "Storage", "Pmod MicroSD card slot + 16 GB microSD", "Digilent", "410-308", 1, "Digi-Key",
     15, 25, "1-2 wk", E, "https://digilent.com", "For the Linux root file system once LiteDRAM is in."),
    (S1A, R, "Software", "AMD Vivado ML Standard (free licence covers XC7A100T)", "AMD", "Vivado ML Standard", 1, "amd.com",
     0, 0, "Download", E, "https://www.amd.com/en/products/software/adaptive-socs-and-fpgas/vivado.html",
     "Needs a free AMD account; Linux or Windows PC."),
    (S1A, O, "FPGA board", "Larger FPGA for CVA6 RV64 + MMU + Vortex GPU (XC7A200T)", "Digilent", "Nexys Video 410-316", 1, "Digi-Key",
     550, 700, "2-6 wk", E, "https://digilent.com", "Only when the design outgrows the Arty (Vortex GPU)."),
    # ---------------- Stage 1B: Aurora-Nano-U test chip ----------------
    (S1B, R, "Fabrication", "IHP SG13G2 free open-source MPW slot (2 x 2 mm, bare dies)", "IHP Microelectronics", "Open-source MPW", 1, "IHP (GitHub PR to IHP-Open-DesignLib)",
     0, 0, "~8 months from tape-in", V, "https://ihp-open-ip.readthedocs.io/en/latest/",
     "Free for open-source, non-commercial designs under ~2 mm2; our die is 4 mm2 so ask IHP if it can be accepted or shrink it. Selection is competitive."),
    (S1B, O, "Fabrication", "IHP SG13G2 paid MPW area, 4 mm2 (EUR ~2,800/mm2)", "IHP Microelectronics", "SG13G2 MPW", 1, "IHP direct",
     12100, 13000, "Tape-in Mar 2027, ~8 months", E, "https://www.ihp-microelectronics.com", "EUR 11,200 converted at ~1.08-1.16. Fallback if the free slot is refused."),
    (S1B, O, "Fabrication", "SCL Mohali 180 nm via a C2S partner institute (ChipIN MPW)", "SCL / C-DAC ChipIN", "SCL 180 nm MPW", 1, "C2S partner institute",
     0, 0, "~10 months from submission", E, "https://c2s.gov.in/MPW-VI_through_ChipIN.jsp", "Free to C2S institutes; packaged QFN-16 chips come back."),
    (S1B, O, "Fabrication", "Tiny Tapeout TTIHP27a tiles (shrunk design, 64 B weights)", "Tiny Tapeout", "TTIHP27a", 1, "app.tinytapeout.com",
     300, 1500, "Closes 2027-03-08; ships ~Aug 2027", Q, "https://www.tinytapeout.com/runs", "Cheapest first silicon; you get a packaged chip on a demo board."),
    (S1B, O, "Fabrication", "wafer.space GF180MCU Run 3 quarter slot (1.94 x 2.53 mm, 1,000 dies)", "wafer.space", "GF180 quarter slot", 1, "Crowd Supply",
     2000, 3000, "Run 3 'coming soon'", V, "https://www.crowdsupply.com/wafer-space/gf180mcu-run-3",
     "$2,000 early bird. Design must be re-run on the open GF180MCU PDK (area estimate 1.41 mm2 fits)."),
    (S1B, O, "Packaging", "wafer.space wire-bond onto small PCBs (1,000 dies)", "wafer.space", "Wire-bond option", 1, "Crowd Supply",
     1500, 1500, "With the run", V, "https://www.crowdsupply.com/wafer-space/gf180mcu-run-3", "Only with the wafer.space route."),
    (S1B, R, "Packaging", "Package bare IHP dies in QFN-24 (10-20 parts)", "IHP or a packaging house (e.g. Europractice partner)", "QFN-24", 1, "Quote",
     500, 2500, "4-8 wk", Q, "", "IHP returns bare dies; bonding plan in tapeout/ihp-sg13g2/bonding-plan-qfn24."),
    (S1B, R, "Test board", "Test PCB, 2-layer, 5 pcs + assembly", "JLCPCB", "Custom (to design)", 1, "JLCPCB",
     30, 80, "1-2 wk", E, "https://jlcpcb.com", "Chip, 100 nF + 1 uF per supply, Pico header, SMA clock (test-plan.md)."),
    (S1B, R, "Test board", "Open-top QFN test socket (QFN-24 or QFN-16, 0.5 mm)", "Plastronics / Loranger / generic", "QFN socket", 1, "AliExpress / Digi-Key",
     40, 250, "2-4 wk", E, "", "Lets you swap chips without soldering."),
    (S1B, R, "Test host", "Raspberry Pi Pico 2 (SPI host for host_test_pico.py)", "Raspberry Pi", "SC1631", 2, "Digi-Key / Adafruit",
     5, 7, "In stock", E, "https://www.raspberrypi.com/products/raspberry-pi-pico-2/", ""),
    # ---------------- Stage 2: POC glasses on the QCS8550 kit ----------------
    (S2, R, "Compute", "TurboX C8550 development kit (QCS8550 SoM, IMX577 + OV9282 cameras, 2 speakers, PSU)", "Thundercomm", "C8550-EN", 1, "thundercomm.com store",
     1599, 1599, "Ask sales (sales@thundercomm.com)", V, "https://www.thundercomm.com/product/c8550-development-kit/",
     "Same die as QCM8550 minus the modem. HDMI out + DP over USB-C give one output per eye."),
    (S2, O, "Compute", "Open-Q 8550CS dev kit (16 GB LPDDR5X, 128 GB UFS), alternative or 2nd kit", "Lantronix", "LOQ-8550-EVK", 1, "Lantronix eStore / Digi-Key",
     1500, 1500, "Not stated", V, "https://estore.lantronix.com/products/open-q-8550-development-kit", "No cameras or display included."),
    (S2, R, "5G", "5G Sub-6 M.2 module (Rel 16)", "Quectel", "RM520N-GL (RM520NGLAA-M20-SGASA)", 1, "Sixfab / Waveshare",
     300, 300, "In stock", V, "https://shop.sixfab.com/products/quectel-rm520n-gl-5g-module", "Stands in for the QCM8550's on-die modem."),
    (S2, R, "5G", "M.2 5G to USB 3 adapter/enclosure", "Waveshare", "USB 3.2 Gen1 5G dongle (no module)", 1, "Waveshare",
     40, 90, "1-2 wk", E, "https://www.waveshare.com/usb-3.2-gen1-5g-dongle.htm", ""),
    (S2, R, "5G", "5G antennas (4 x, SMA/IPEX) + nano SIM data plan", "any", "-", 1, "Amazon / carrier",
     30, 80, "1 wk", E, "", ""),
    (S2, R, "Display + optics", "Dual 0.49 in 1920x1080 micro-OLED + birdbath optics + Type-C dual driver board", "Tindie seller (BOE/SeeYA panels)", "0.49 micro-OLED birdbath module", 1, "Tindie",
     558, 700, "2-3 wk", V, "https://www.tindie.com/products/oled-module/049-micro-oled-display-birdbath-optics-module",
     "$558 listed; driver board choice may add cost. Plugs into the kit's DP/HDMI."),
    (S2, O, "Display + optics", "0.39 in 1920x1080 micro-OLED, MIPI (for driving straight from the kit's DSI later)", "DisplayModule", "DM-OLED039-694", 2, "displaymodule.com",
     139, 139, "In stock", V, "https://www.displaymodule.com/products/0-39-inch-micro-oled-display-1920x1080-with-mipi-i2c", "Adapter DM-ADTTR-027, price on request."),
    (S2, O, "Display + optics", "Sony ECX343EN 0.39 in micro-OLED (production-grade alternative)", "Sony", "ECX343EN", 2, "Framos / Macnica",
     250, 500, "Quote", Q, "https://framos.com/products/microdisplays/sony-ecx343e-26859/", ""),
    (S2, O, "Display + optics", "Full-color microLED projector evaluation kit", "JBD", "Hummingbird series dev kit", 1, "JBD sales (NDA)",
     5000, 20000, "Quote", Q, "https://www.jb-display.com", "Proves the production display; not needed for a first wearable."),
    (S2, O, "Display + optics", "Waveguide evaluation kit", "Vuzix / Lumus / Dispelix / DigiLens", "Eval kit", 1, "Vendor sales (NDA)",
     5000, 30000, "Quote", Q, "https://www.vuzix.com/pages/waveguides", ""),
    (S2, R, "Cameras", "Camera FPC extension cables (kit cameras to the glasses front)", "Thundercomm / generic", "-", 2, "Thundercomm / AliExpress",
     15, 40, "2 wk", E, "", "Keep MIPI runs under ~30 cm; otherwise use the USB camera below."),
    (S2, O, "Cameras", "12 MP USB UVC camera module (fallback for long cable runs)", "Arducam", "12 MP UVC (IMX708 class)", 1, "Arducam / Amazon",
     40, 70, "1 wk", E, "https://www.arducam.com", ""),
    (S2, R, "Sensors", "9-axis IMU on the glasses (head tracking)", "Adafruit (CEVA BNO085)", "4754", 1, "Adafruit / Digi-Key",
     20, 25, "In stock", E, "https://www.adafruit.com/product/4754", "Read over USB via a Pico, or I2C from the kit."),
    (S2, R, "Audio", "USB MEMS microphone array (voice + captions)", "Seeed", "ReSpeaker USB Mic Array", 1, "Seeed / Digi-Key",
     40, 80, "1-2 wk", E, "https://www.seeedstudio.com", "Kit includes 2 speakers."),
    (S2, R, "Touch", "Trackpad controller evaluation kit", "Azoteq", "IQS7211AEV02A-S (IQS7211E family)", 1, "Arrow / Mouser",
     40, 100, "2-4 wk", E, "https://www.arrow.com/en/products/iqs7211aev02a-s/azoteq-corporation", ""),
    (S2, R, "Touch", "Temple touchpad sensor flex, 55 x 12 mm (5 pcs)", "JLCPCB / PCBWay", "Custom flex", 1, "JLCPCB flex",
     40, 150, "2-3 wk", E, "https://jlcpcb.com", ""),
    (S2, R, "I/O board", "Aurora I/O carrier PCB, 5 pcs assembled (buttons, Hall, privacy LED, pogo, NTC)", "JLCPCB", "hardware/io-carrier rev A", 1, "JLCPCB PCBA",
     60, 180, "1-3 wk", E, "https://jlcpcb.com", "Files: aurora_io_carrier_gerbers.zip + BOM + CPL. Re-map J1 to the kit's expansion header first."),
    (S2, R, "Power", "USB-C PD power bank, 100 W+ (belt pack)", "Anker / UGREEN", "100-140 W PD", 1, "Amazon",
     80, 150, "1 wk", E, "", "Kit is a bench board, so the POC is a tethered wearable: kit + battery in a belt pack."),
    (S2, R, "Power", "USB-C PD trigger cable to DC barrel (kit's input voltage)", "generic", "PD decoy 12 V", 2, "Amazon",
     8, 15, "1 wk", E, "", "Check the kit PSU voltage first."),
    (S2, R, "Power", "Head-unit LiPo cells (displays/IMU if not powered over USB), 501045-class with PCM", "generic / Adafruit", "501045", 2, "Adafruit / AliExpress",
     6, 12, "1-2 wk", E, "", ""),
    (S2, R, "Mechanical", "3D-printed glasses front + arms, SLA/MJF, 3 iterations", "JLC3DP / PCBWay", "Custom", 3, "JLC3DP",
     60, 250, "1 wk each", E, "https://jlc3dp.com", "Needs STL export from CAD (to do)."),
    (S2, R, "Mechanical", "3D-printed belt-pack enclosure for the kit", "JLC3DP", "Custom", 1, "JLC3DP",
     30, 80, "1 wk", E, "https://jlc3dp.com", ""),
    (S2, R, "Mechanical", "Spring hinges, screws, graphite sheet, foam, adhesives", "various", "-", 1, "AliExpress / Digi-Key",
     30, 80, "2 wk", E, "", ""),
    (S2, R, "Cables", "USB-C DP alt-mode cables 1 m (2) + powered USB 3 hub", "any", "-", 1, "Amazon",
     40, 80, "1 wk", E, "", ""),
    # ---------------- Stage 3: custom QCM8550 board (10 boards) ----------------
    (S3, R, "Engineering", "Board design service: schematic + 10-12 layer HDI layout from the Qualcomm reference, Android BSP bring-up", "Thundercomm / Lantronix / eInfochips / Quectel", "NRE", 1, "Design house",
     100000, 400000, "4-9 months", Q, "", "Includes access to the QCM8550 reference design under Qualcomm NDA."),
    (S3, R, "SoC", "Qualcomm QCM8550 SoC", "Qualcomm", "QCM8550", 10, "Qualcomm / authorised distributor via design house",
     150, 250, "12-20 wk", Q, "https://www.qualcomm.com/internet-of-things/products/q8-series/qcm8550", "Not sold off the shelf; needs a Qualcomm account and agreement."),
    (S3, R, "Power", "PMIC set: PMK8550, PM8550, PM8550VS x2-4, PM8550VE, PMR735D, PM8010", "Qualcomm", "PMK8550 etc.", 10, "with the SoC",
     25, 45, "with the SoC", Q, "", ""),
    (S3, R, "Memory", "LPDDR5X-8400 16 GB PoP (validated list)", "Micron / Samsung / SK hynix", "per reference design", 10, "Distributor",
     60, 110, "8-16 wk", E, "", ""),
    (S3, R, "Storage", "UFS 4.0 256 GB", "Micron / Samsung / Kioxia", "per reference design", 10, "Distributor",
     25, 45, "8-16 wk", E, "", ""),
    (S3, R, "Radio", "FastConnect 7800 Wi-Fi 7 / BT 5.3", "Qualcomm", "FastConnect 7800", 10, "with the SoC",
     15, 25, "with the SoC", Q, "", ""),
    (S3, R, "Radio", "5G RF: SDR735-class transceiver + RF front-end modules (sub-6)", "Qualcomm", "SDR735 + RFFE", 10, "with the SoC",
     20, 45, "with the SoC", Q, "", "Leave off for the phone-paired version."),
    (S3, R, "Radio", "GNSS LNA", "Infineon", "BGA524N6", 10, "Digi-Key",
     0.5, 1, "In stock", E, "", ""),
    (S3, R, "Sensors", "IMU", "ST", "LSM6DSV16XTR", 10, "Digi-Key / Mouser", 4, 6, "In stock", E, "", ""),
    (S3, R, "Sensors", "Magnetometer", "Memsic", "MMC5603NJ", 10, "Digi-Key", 1.5, 3, "In stock", E, "", ""),
    (S3, R, "Sensors", "Barometer", "Bosch", "BMP585", 10, "Digi-Key", 3, 5, "In stock", E, "", ""),
    (S3, R, "Sensors", "Light + proximity", "ams OSRAM", "TMD2635", 10, "Digi-Key", 1.5, 3, "In stock", E, "", ""),
    (S3, R, "Touch", "Trackpad controller", "Azoteq", "IQS7211E", 10, "Digi-Key", 1.5, 3, "In stock", E, "", ""),
    (S3, R, "Audio", "Smart speaker amplifier", "Cirrus Logic", "CS35L41", 20, "Distributor", 1.5, 3, "8 wk", E, "", ""),
    (S3, R, "Audio", "MEMS microphone, PDM", "Infineon", "IM69D130V01", 30, "Digi-Key", 1.5, 3, "In stock", E, "", ""),
    (S3, R, "Audio", "Micro speaker 15 x 11 mm, 0.5 W", "AAC / Goertek / generic", "1511 class", 20, "Alibaba", 1, 4, "2-4 wk", E, "", ""),
    (S3, R, "Cameras", "12 MP RGB camera module", "Sony (module maker)", "IMX681 module", 10, "Camera-module maker", 15, 40, "8-12 wk", Q, "", ""),
    (S3, R, "Cameras", "Global-shutter tracking camera module", "OmniVision", "OV9282 module", 10, "Arducam / module maker", 20, 40, "4-8 wk", E, "", ""),
    (S3, R, "Power", "Charger", "TI", "BQ25620", 10, "Digi-Key", 1.5, 3, "In stock", E, "", ""),
    (S3, R, "Power", "Fuel gauge", "TI", "BQ27427", 10, "Digi-Key", 1, 2, "In stock", E, "", ""),
    (S3, R, "Power", "Cell protection", "TI", "BQ2970", 20, "Digi-Key", 0.3, 0.8, "In stock", E, "", ""),
    (S3, R, "Power", "Camera load switch (privacy LED rule)", "TI", "TPS22916", 10, "Digi-Key", 0.3, 0.7, "In stock", E, "", ""),
    (S3, R, "I/O", "Tact switches (power, shutter, vol +/-)", "C&K", "KMR221GLFS", 40, "Digi-Key", 0.4, 0.8, "In stock", E, "", ""),
    (S3, R, "I/O", "Hall switch (fold sensor)", "TI", "DRV5032FB", 10, "Digi-Key", 0.4, 0.8, "In stock", E, "", ""),
    (S3, R, "I/O", "NTC thermistors 10k", "Murata", "NCP03XH103", 40, "Digi-Key", 0.1, 0.2, "In stock", E, "", ""),
    (S3, R, "Antennas", "5G / Wi-Fi / GNSS chip antennas", "Ignion / Taoglas", "per RF design", 10, "Digi-Key", 5, 15, "In stock", E, "", ""),
    (S3, R, "Passives", "Passives, connectors, shields, flex connectors per board", "Murata / Hirose / various", "-", 10, "Digi-Key / LCSC", 15, 35, "In stock", E, "", ""),
    (S3, R, "Display + optics", "microLED projector per eye (samples)", "JBD", "Hummingbird / 0.13 in panel", 20, "JBD sales (NDA)", 300, 1000, "Quote", Q, "https://www.jb-display.com", ""),
    (S3, R, "Display + optics", "Waveguide lens pair (samples)", "Vuzix / Lumus / Dispelix / DigiLens", "-", 10, "Vendor sales (NDA)", 500, 3000, "Quote", Q, "", ""),
    (S3, R, "PCB", "Main board 65 x 17 mm, 10-12 layer any-layer HDI, 0.8 mm (10 pcs + 10 spare bare)", "JLCPCB HDI / PCBWay / NextPCB / design house EMS", "Custom", 1, "PCB fab",
     3000, 10000, "3-5 wk", Q, "https://jlcpcb.com/pcb-fabrication/hdi-pcb", "JLCPCB HDI covers 4-24 layers, 1st-3rd order."),
    (S3, R, "PCB", "Radio/left-arm board + hinge and frame flex (rigid-flex)", "PCBWay / JLCPCB", "Custom", 1, "PCB fab",
     1000, 4000, "3-5 wk", Q, "", ""),
    (S3, R, "Assembly", "SMT assembly with PoP, underfill, X-ray inspection (10 boards)", "Design-house EMS / PCBWay", "PCBA", 1, "Assembler",
     3000, 8000, "2-4 wk", Q, "", "Fine-pitch PoP needs an assembler with X-ray and rework."),
    (S3, R, "Power", "Custom battery cells 46 x 10 x 6 mm, tooling + 20 samples", "Grepow / ATL / Sunwoda", "Custom", 1, "Grepow",
     1500, 6000, "8-16 wk", Q, "https://www.grepow.com", ""),
    (S3, R, "Mechanical", "Frame prototypes: CNC or soft-tooled molding, 10 sets", "Protolabs / Xometry", "Custom", 1, "Protolabs / Xometry",
     2000, 10000, "2-4 wk", E, "https://www.xometry.com", ""),
    (S3, O, "Test", "RF pre-scan and antenna tuning (before FCC/CE)", "Test lab", "-", 1, "Local EMC lab", 5000, 20000, "2-4 wk", E, "", ""),
    (S3, O, "Tools", "JTAG/trace debugger for Qualcomm bring-up", "Lauterbach", "TRACE32 PowerDebug", 1, "Lauterbach", 10000, 20000, "4-8 wk", Q, "https://www.lauterbach.com", "Design house may lend theirs."),
    # ---------------- Tools and bench (shared) ----------------
    (ST, R, "Power", "Power profiler (battery-life measurements)", "Nordic", "NRF-PPK2", 1, "Digi-Key", 107.30, 107.30, "In stock", V, "https://www.digikey.com/en/products/detail/nordic-semiconductor-asa/NRF-PPK2/13557476", ""),
    (ST, R, "Scope", "Oscilloscope 70 MHz, 4 ch, 12-bit", "Rigol", "DHO804", 1, "Batronix / TEquipment", 420, 520, "In stock", V, "https://www.batronix.com/shop/oscilloscopes/Rigol-DHO804.html", "EUR 389 net."),
    (ST, R, "Logic", "Logic analyser 8 ch", "Saleae", "Logic 8", 1, "saleae.com", 500, 550, "1 wk", E, "https://www.saleae.com", "A $20-60 clone works for SPI only."),
    (ST, R, "Power", "Bench power supply, 2 ch 30 V 5 A", "Korad / Siglent", "KA3305P / SPD3303X-E", 1, "Amazon / Digi-Key", 180, 400, "1 wk", E, "", ""),
    (ST, R, "Meter", "Multimeter", "Fluke", "117", 1, "Digi-Key / Amazon", 200, 260, "In stock", E, "", ""),
    (ST, R, "Thermal", "Thermal camera (arm temperature)", "InfiRay", "P2 Pro", 1, "Amazon", 230, 300, "1 wk", E, "", ""),
    (ST, R, "Soldering", "Soldering station", "Hakko", "FX-951", 1, "Digi-Key / Amazon", 280, 350, "1 wk", E, "", ""),
    (ST, R, "Soldering", "Hot-air rework station", "Quick / Atten", "861DW / ST-862D", 1, "Amazon", 120, 400, "1 wk", E, "", ""),
    (ST, R, "Inspection", "Stereo microscope 7-45x with stand", "AmScope", "SM-4 class", 1, "Amazon", 250, 600, "1 wk", E, "", ""),
    (ST, R, "Misc", "ESD mat + strap, tweezers, flux, solder, calipers, USB-UART adapter", "various", "-", 1, "Amazon / Digi-Key", 120, 250, "1 wk", E, "", ""),
    (ST, O, "Compute", "Linux build machine for Android/Qualcomm Linux (16+ cores, 64 GB, 2 TB)", "any", "-", 1, "any", 0, 2500, "1 wk", E, "", "$0 if you use an existing PC or a cloud VM."),
]

SEND = [
    # (stage, what, files, to whom, contact/how, cost, what comes back)
    (S1A, "Nothing to send. Buy the Arty, build and load the bitstream yourself.",
     "g1/fpga/arty-a7 (top, pins, Vivado script); g1/sw (Linux build)", "You (Vivado on your PC)",
     "Order 410-319-1 from Digi-Key; install Vivado ML Standard; run the script in g1/fpga/arty-a7", "$350", "G1 running on a real FPGA"),
    (S1B, "Free open-source MPW request (first choice)",
     "tapeout/ihp-sg13g2/submission/aurora_nano_u (README, metadata.json, LICENSE, GDS, reports)", "IHP Microelectronics",
     "Fork github.com/IHP-GmbH/IHP-Open-DesignLib, add the folder, open a pull request; email ihp@ihp-microelectronics.com with the cover letter in tapeout/ihp-sg13g2/cover-letters.md",
     "$0", "Bare dies ~8 months after tape-in"),
    (S1B, "Free route in India", "tapeout/scl-180 (RTL, SDC, scripts, testbench, pinout, bonding-table.xlsx)",
     "A C2S partner institute (IIT/NIT professor), who submits to ChipIN at C-DAC",
     "Send the partner letter in tapeout/scl-180/cover-letters.md to a VLSI professor; they submit via chipin@cdac.in (support.c2s@meity.gov.in for C2S)",
     "$0", "Packaged QFN-16 chips ~10 months after submission"),
    (S1B, "Low-cost backups", "Shrunk design (KW/RW/WAW parameters) or a GF180MCU re-run of the same RTL",
     "Tiny Tapeout (TTIHP27a, closes 2027-03-08) or wafer.space (GF180 Run 3)",
     "app.tinytapeout.com (GitHub repo submission); crowdsupply.com/wafer-space", "$300-1,500 / $2,000-3,000", "Chip on demo board / 1,000 dies"),
    (S1B, "Test board order", "Test-board Gerbers, BOM, CPL (to be drawn from tapeout/common/test-plan.md)", "JLCPCB",
     "jlcpcb.com upload, PCBA option", "$30-80", "5 assembled test boards"),
    (S2, "Dev kit order", "Nothing to send; order online", "Thundercomm",
     "thundercomm.com C8550 Development Kit page, or sales@thundercomm.com", "$1,599", "QCS8550 kit with 2 cameras"),
    (S2, "I/O carrier board", "aurora_io_carrier_gerbers.zip, aurora_io_carrier_BOM_JLCPCB.csv, aurora_io_carrier_CPL_JLCPCB.csv (project files)", "JLCPCB",
     "jlcpcb.com: upload the Gerber zip, choose 0.8 mm, PCBA, upload BOM + CPL. First re-map J1 to the kit's expansion header", "$60-180", "5 assembled boards"),
    (S2, "Touchpad flex", "Flex Gerbers (to be drawn: 55 x 12 mm sensor + IQS7211E)", "JLCPCB flex",
     "jlcpcb.com, flexible PCB", "$40-150", "5 flex sensors"),
    (S2, "Frame prints", "STL of the POC front, arms and belt pack (export from CAD; scripts/glasses_render has the model)", "JLC3DP or PCBWay 3D",
     "jlc3dp.com upload, SLA resin or MJF nylon", "$60-250 per set", "Printed frame"),
    (S3, "Start the custom board", "docs/glasses-board.md, docs/glasses-packaging.md, block diagram, this BOM", "A Qualcomm design house: Thundercomm, Lantronix, eInfochips (Arrow) or Quectel",
     "Their sales contact forms; ask for QCM8550 reference design access, NDA and a quote for schematic + HDI layout + BSP", "$100k-400k NRE", "Schematic, layout, Gerbers, BSP"),
    (S3, "SoC and PMIC supply", "Signed agreement from the design house", "Qualcomm (through the design house or an authorised distributor)",
     "qualcomm.com QCM8550 page, Contact Sales", "$150-250 per SoC (est.)", "Chips and PMIC set"),
    (S3, "Board fab + assembly", "Gerbers/ODB++, IPC-356 netlist, stack-up, drill, BOM, CPL, assembly drawing, X-ray requirement", "Design house EMS, or JLCPCB HDI / PCBWay HDI + PCBA",
     "Online quote with the HDI options, or the design house's own factory", "$7k-22k for 10", "10 assembled boards"),
    (S3, "Displays and optics", "Optical spec (FOV, brightness, IPD range), NDA", "JBD (microLED); Vuzix / Lumus / Dispelix / DigiLens (waveguides)",
     "Vendor sales pages", "$800-4,000 per pair (est.)", "Projector + waveguide samples"),
    (S3, "Custom batteries", "Cell drawing 46 x 10 x 6 mm, capacity and C-rate target (glasses-packaging.md)", "Grepow (or ATL, Sunwoda)",
     "grepow.com contact form", "$1.5k-6k", "Tooling + samples"),
    (S3, "Frame prototypes", "STEP files of the frame", "Protolabs or Xometry", "Online upload", "$2k-10k", "10 frame sets"),
]


def main(out):
    wb = Workbook()
    font = "Arial"
    hdr_fill = PatternFill("solid", fgColor="1F2937")
    hdr_font = Font(name=font, bold=True, color="FFFFFF")
    base = Font(name=font, size=10)
    blue = Font(name=font, size=10, color="0000FF")
    bold = Font(name=font, size=10, bold=True)
    thin = Side(style="thin", color="D1D5DB")
    border = Border(bottom=thin)
    wrap = Alignment(wrap_text=True, vertical="top")
    money = '$#,##0;($#,##0);"-"'
    money2 = '$#,##0.00;($#,##0.00);"-"'

    # ---------- BOM sheet ----------
    bom = wb.active
    bom.title = "BOM"
    heads = ["ID", "Stage", "Required?", "Category", "Item", "Manufacturer", "Part number", "Qty", "Supplier",
             "Unit price low (USD)", "Unit price high (USD)", "Total low (USD)", "Total high (USD)",
             "Lead time", "Price basis", "Link", "Notes"]
    widths = [7, 24, 10, 14, 48, 24, 24, 6, 22, 12, 12, 12, 12, 18, 20, 40, 48]
    for c, (h, w) in enumerate(zip(heads, widths), 1):
        cell = bom.cell(row=1, column=c, value=h)
        cell.font, cell.fill, cell.alignment = hdr_font, hdr_fill, Alignment(wrap_text=True, vertical="center")
        bom.column_dimensions[get_column_letter(c)].width = w
    bom.freeze_panes = "F2"
    counters = {}
    prefix = {S1A: "1A", S1B: "1B", S2: "2", S3: "3", ST: "T"}
    for i, row in enumerate(ROWS, 2):
        st, req, cat, item, mfr, pn, qty, sup, lo, hi, lead, basis, link, notes = row
        counters[st] = counters.get(st, 0) + 1
        vals = [f"{prefix[st]}-{counters[st]:02d}", st, req, cat, item, mfr, pn, qty, sup, lo, hi,
                f"=H{i}*J{i}", f"=H{i}*K{i}", lead, basis, link, notes]
        for c, v in enumerate(vals, 1):
            cell = bom.cell(row=i, column=c, value=v)
            cell.font = blue if c in (8, 10, 11) else base
            cell.alignment = wrap
            cell.border = border
        for c in (10, 11):
            bom.cell(row=i, column=c).number_format = money2
        for c in (12, 13):
            bom.cell(row=i, column=c).number_format = money
        if link:
            bom.cell(row=i, column=16).hyperlink = link
            bom.cell(row=i, column=16).font = Font(name=font, size=10, color="1D4ED8", underline="single")
        if basis == V:
            bom.cell(row=i, column=15).fill = PatternFill("solid", fgColor="DCFCE7")
        elif basis == Q:
            bom.cell(row=i, column=15).fill = PatternFill("solid", fgColor="FEF3C7")
    last = len(ROWS) + 1
    t = last + 2
    bom.cell(row=t, column=5, value="All lines (required + optional)").font = bold
    bom.cell(row=t, column=12, value=f"=SUM(L2:L{last})").number_format = money
    bom.cell(row=t, column=13, value=f"=SUM(M2:M{last})").number_format = money
    for c in (12, 13):
        bom.cell(row=t, column=c).font = bold
    bom.auto_filter.ref = f"A1:Q{last}"

    # ---------- Summary sheet ----------
    sm = wb.create_sheet("Summary", 0)
    sm.column_dimensions["A"].width = 34
    for col in "BCDEFG":
        sm.column_dimensions[col].width = 16
    sm["A1"] = "Aurora: build bill of materials, by stage"
    sm["A1"].font = Font(name=font, size=14, bold=True)
    sm["A2"] = "Totals are formulas over the BOM sheet. Edit Qty and unit prices there (blue cells)."
    sm["A2"].font = base
    h = ["Stage", "Required low", "Required high", "Optional low", "Optional high", "All low", "All high"]
    for c, v in enumerate(h, 1):
        cell = sm.cell(row=4, column=c, value=v)
        cell.font, cell.fill = hdr_font, hdr_fill
    for r, st in enumerate(STAGES, 5):
        sm.cell(row=r, column=1, value=st).font = base
        sm.cell(row=r, column=2, value=f'=SUMIFS(BOM!$L$2:$L${last},BOM!$B$2:$B${last},$A{r},BOM!$C$2:$C${last},"Required")')
        sm.cell(row=r, column=3, value=f'=SUMIFS(BOM!$M$2:$M${last},BOM!$B$2:$B${last},$A{r},BOM!$C$2:$C${last},"Required")')
        sm.cell(row=r, column=4, value=f'=SUMIFS(BOM!$L$2:$L${last},BOM!$B$2:$B${last},$A{r},BOM!$C$2:$C${last},"Optional")')
        sm.cell(row=r, column=5, value=f'=SUMIFS(BOM!$M$2:$M${last},BOM!$B$2:$B${last},$A{r},BOM!$C$2:$C${last},"Optional")')
        sm.cell(row=r, column=6, value=f"=B{r}+D{r}")
        sm.cell(row=r, column=7, value=f"=C{r}+E{r}")
        for c in range(2, 8):
            sm.cell(row=r, column=c).number_format = money
            sm.cell(row=r, column=c).font = Font(name=font, size=10, color="008000")
    tr = 5 + len(STAGES)
    sm.cell(row=tr, column=1, value="Total").font = bold
    for c in range(2, 8):
        col = get_column_letter(c)
        cell = sm.cell(row=tr, column=c, value=f"=SUM({col}5:{col}{tr-1})")
        cell.number_format, cell.font = money, bold
    notes = [
        "",
        "How to read this",
        "Required = needed for that stage to work. Optional = alternative routes, upgrades, or production-optics evaluation.",
        "Stage 1B lists several fab routes; only one is required in practice. The free IHP slot is the required line ($0); the paid IHP slot, SCL, Tiny Tapeout and wafer.space are optional alternatives.",
        "Stage 3 quantities are for 10 boards. Its NDA-gated parts (SoC, PMICs, RF, memory) are estimates until the design house quotes.",
        "Price basis: green = price checked online in December 2026; yellow = quote needed, estimate shown; others = planning estimates.",
        "Prices are USD, before tax, shipping and import duty. EUR converted at about 1.08-1.16.",
    ]
    for i, n in enumerate(notes, tr + 1):
        sm.cell(row=i, column=1, value=n).font = bold if n == "How to read this" else base

    # ---------- Send-to sheet ----------
    sd = wb.create_sheet("What to send to whom", 1)
    h2 = ["Stage", "What", "Files to send", "To whom", "How to contact / submit", "Cost", "What comes back"]
    w2 = [24, 30, 50, 34, 58, 18, 28]
    for c, (v, w) in enumerate(zip(h2, w2), 1):
        cell = sd.cell(row=1, column=c, value=v)
        cell.font, cell.fill = hdr_font, hdr_fill
        sd.column_dimensions[get_column_letter(c)].width = w
    for r, row in enumerate(SEND, 2):
        for c, v in enumerate(row, 1):
            cell = sd.cell(row=r, column=c, value=v)
            cell.font, cell.alignment, cell.border = base, wrap, border
    sd.freeze_panes = "B2"

    wb.save(out)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "docs/build/aurora-build-bom.xlsx")
