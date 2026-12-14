"""Aurora-Nano-U daughter board: parts, nets and placement.

A small two-layer board that carries the Aurora-Nano-U NPU test chip inside
the glasses frame, next to the QCM8550/QCS8550 main board, as a low-power AI
helper (wake word, gesture). The main board talks to it over SPI through a
12-pin 0.5 mm FPC, gets an interrupt when a run finishes, and switches the
whole board on and off with one enable line.

This file is the single source of truth. `build.py` turns it into the KiCad
schematic, the PCB, and the fabrication files.

Coordinates: board origin is the top-left corner, x along the arm (mm), y
down. The FPC enters at x = 0. All parts are on the top side, so the board
house assembles one side only. For bench bring-up, plug a 12-pin 0.5 mm FPC
into J1 and a cheap FPC-to-2.54 mm breakout board on the other end.

Chip variant: CHIP = "ihp" is the IHP SG13G2 chip (SMACD 2027 / Open-Silicon
route) in the QFN-24 bonding plan from tapeout/ihp-sg13g2/pinout.md, 1.2 V
core. The SCL 180 nm chip (QFN-16 7 x 7 mm, 1.8 V core) needs another
footprint and the 1.8 V LDO; see README.md.
"""

CHIP = "ihp"

PROJECT = "aurora_nano_u_daughter"
TITLE = "Aurora-Nano-U daughter board"
REV = "A"

BOARD_W = 36.0
BOARD_H = 13.0
BOARD_THICKNESS = 0.8
CORNER_R = 1.0
EDGE_CLEARANCE = 0.25  # JLCPCB minimum for a milled edge is 0.2 mm

R0402 = "Resistor_SMD:R_0402_1005Metric"
C0402 = "Capacitor_SMD:C_0402_1005Metric"
SOT235 = "Package_TO_SOT_SMD:SOT-23-5"

# ---------------------------------------------------------------------------
# Link to the main board, 12-pin 0.5 mm FPC. Host side is the main board's
# 1.8 V GPIO domain (VIO). For a bench test with a Raspberry Pi Pico, feed
# VIO with the Pico's 3.3 V and VBAT with its 5 V VSYS.
# ---------------------------------------------------------------------------
J1_PINS = {
    1: "VBAT", 2: "GND", 3: "SPI_SCK", 4: "VIO",
    5: "SPI_CS_N", 6: "NANO_BUSY", 7: "SPI_MISO", 8: "SPI_MOSI",
    9: "NANO_IRQ", 10: "NANO_RST_N", 11: "NANO_EN", 12: "GND",
    "MP": "GND",
}

# Aurora-Nano-U, IHP SG13G2, QFN-24 bonding table (tapeout/ihp-sg13g2/pinout.md).
# VSS and IOVSS are tied to board ground; the exposed pad is the die attach.
U1_PINS = {
    2: "N_BUSY", 3: "GND", 4: "IOVDD", 5: "N_IRQ",
    8: "N_CLK", 9: "VDD", 10: "GND", 11: "N_RST_N",
    14: "N_MOSI", 15: "IOVDD", 16: "GND", 17: "N_MISO",
    20: "N_CS_N", 21: "GND", 22: "VDD", 23: "N_SCK",
    25: "GND",
}

# TXS0108E, A side on VIO (1.8 V host), B side on the chip's 3.3 V pads.
# Pin numbers are the same for the PW (TSSOP-20) and RGY (VQFN-20) packages.
# Channels are picked so the A side lines up with J1 and the B side with the
# chip's pads, which keeps the 2-layer routing short.
U2_PINS = {
    1: "SPI_SCK", 20: "N_SCK",       # A1 / B1
    3: "SPI_CS_N", 18: "N_CS_N",     # A2 / B2
    4: "NANO_BUSY", 17: "N_BUSY",    # A3 / B3
    5: "SPI_MISO", 16: "N_MISO",     # A4 / B4
    6: "SPI_MOSI", 15: "N_MOSI",     # A5 / B5
    7: "NANO_IRQ", 14: "N_IRQ",      # A6 / B6
    8: "NANO_RST_N", 13: "N_RST_N",  # A7 / B7
    2: "VIO", 19: "3V3", 10: "TXS_OE", 11: "GND",
    # The exposed pad (21) is left unconnected, which TI allows.
}

CORE_LDO = {
    "ihp": ("TLV75512PDBV", "TI TLV75512PDBVR", "1.2 V core (IHP SG13G2)"),
    "scl": ("TLV75518PDBV", "TI TLV75518PDBVR", "1.8 V core (SCL 180 nm)"),
}[CHIP]


def cap(ref, value, mpn, n1, x, y, rot=0, n2="GND", group="Decoupling", note=None):
    d = dict(ref=ref, value=value, symbol="Device:C", footprint=C0402, mpn=mpn,
             pins={1: n1, 2: n2}, at=(x, y, rot, "top"), group=group)
    if note:
        d["note"] = note
    return d


C100N = "Samsung CL05B104KO5NNNC"   # LCSC C1525 (JLCPCB Basic)
C1U = "Samsung CL05A105KA5NQNC"     # LCSC C52923 (JLCPCB Basic)

PARTS = [
    # ---- link to the main board ----
    dict(ref="J1", value="FH12-12S-0.5SH", symbol="Connector_Generic_MountingPin:Conn_01x12_MountingPin",
         footprint="Connector_FFC-FPC:Hirose_FH12-12S-0.5SH_1x12-1MP_P0.50mm_Horizontal",
         mpn="Hirose FH12-12S-0.5SH(55)", pins=J1_PINS, at=(4.0, 6.5, 270, "top"), group="Link",
         note="To the QCM8550 main board: SPI, IRQ, BUSY, enable, VBAT, 1.8 V VIO"),
    dict(ref="R5", value="100k", symbol="Device:R", footprint=R0402, mpn="UNI-ROYAL 0402WGF1003TCE",
         pins={1: "NANO_EN", 2: "GND"}, at=(10.0, 11.9, 0, "top"), group="Link",
         note="Keeps the board off while the host pin floats"),

    # ---- the chip ----
    dict(ref="U1", value="Aurora-Nano-U", symbol="Aurora:Aurora-Nano-U_QFN24",
         footprint="Package_DFN_QFN:QFN-24-1EP_4x4mm_P0.5mm_EP2.6x2.6mm",
         mpn="Aurora-Nano-U (IHP SG13G2, QFN-24)", pins=U1_PINS, at=(22.0, 7.0, 0, "top"),
         group="NPU", dnp=True,
         note="Not assembled by the board house: fitted by hand when the chip arrives"),
    cap("C5", "100n", C100N, "VDD", 21.6, 10.5),
    cap("C9", "1u", C1U, "VDD", 29.8, 10.6, 90),
    cap("C6", "100n", C100N, "VDD", 22.0, 3.0),
    cap("C7", "100n", C100N, "IOVDD", 18.2, 10.2, 90),
    cap("C8", "100n", C100N, "IOVDD", 25.8, 6.3, 90),

    # ---- clock ----
    dict(ref="Y1", value="40MHz", symbol="Oscillator:SiT8008xx-2x-xxE",
         footprint="Oscillator:Oscillator_SMD_SiT_PQFN-4Pin_2.5x2.0mm",
         mpn="Seiko Epson X1G0041710150 (SG-210STF 40 MHz)", pins={1: "3V3", 2: "GND", 3: "CLK_OSC", 4: "3V3"},
         at=(27.5, 10.9, 0, "top"), group="Clock",
         note="40 MHz 3.3 V CMOS: the SCL target, 80 % of the IHP 50 MHz target"),
    dict(ref="R1", value="33", symbol="Device:R", footprint=R0402, mpn="Yageo RC0402FR-0733RL",
         pins={1: "CLK_OSC", 2: "N_CLK"}, at=(24.6, 11.6, 0, "top"), group="Clock",
         note="Series termination for the clock"),
    cap("C12", "100n", C100N, "3V3", 26.6, 8.6, group="Clock"),

    # ---- level shifter, 1.8 V host <-> 3.3 V chip pads ----
    dict(ref="U2", value="TXS0108E", symbol="Logic_LevelTranslator:TXS0108EPW",
         footprint="Package_DFN_QFN:Texas_RGY_R-PVQFN-N20_EP2.05x3.05mm",
         mpn="TI TXS0108ERGYR", pins=U2_PINS, at=(12.0, 7.0, 0, "top"), group="Level shift"),
    cap("C10", "100n", C100N, "VIO", 10.0, 2.2, group="Level shift"),
    cap("C11", "100n", C100N, "3V3", 12.8, 2.2, group="Level shift"),
    # OE is held low until ~10 ms after NANO_EN rises, so both supplies are up first.
    dict(ref="R2", value="100k", symbol="Device:R", footprint=R0402, mpn="UNI-ROYAL 0402WGF1003TCE",
         pins={1: "NANO_EN", 2: "TXS_OE"}, at=(10.0, 10.6, 0, "top"), group="Level shift"),
    cap("C13", "100n", C100N, "TXS_OE", 12.4, 10.6, group="Level shift"),

    # ---- power: VBAT -> 3.3 V (pads, shifter, clock) -> core LDO ----
    dict(ref="U3", value="TLV75533PDBV", symbol="Regulator_Linear:TLV75533PDBV", footprint=SOT235,
         mpn="TI TLV75533PDBVR", pins={1: "VBAT", 2: "GND", 3: "NANO_EN", 5: "3V3"},
         at=(33.0, 3.0, 0, "top"), group="Power", note="3.3 V for the chip's pads, shifter and clock"),
    cap("C1", "1u", C1U, "VBAT", 29.8, 2.0, 90, group="Power"),
    cap("C2", "1u", C1U, "3V3", 33.0, 5.6, group="Power"),
    # The core LDO runs from 3.3 V and is enabled by it, so the pads (IOVDD)
    # always come up before the core (VDD), as the test plan asks.
    dict(ref="U4", value=CORE_LDO[0], symbol="Regulator_Linear:" + CORE_LDO[0], footprint=SOT235,
         mpn=CORE_LDO[1], pins={1: "3V3", 2: "GND", 3: "3V3", 5: "VCORE"},
         at=(33.0, 9.6, 0, "top"), group="Power", note=CORE_LDO[2]),
    cap("C4", "1u", C1U, "3V3", 33.0, 7.3, group="Power"),
    cap("C3", "1u", C1U, "VCORE", 33.0, 12.0, group="Power"),
    # 0 ohm links: lift one to put an ammeter in series with the chip's supply.
    dict(ref="R3", value="0", symbol="Device:R", footprint=R0402, mpn="UNI-ROYAL 0402WGF0000TCE",
         pins={1: "3V3", 2: "IOVDD"}, at=(29.8, 5.0, 90, "top"), group="Power",
         note="IOVDD current-measure link"),
    dict(ref="R4", value="0", symbol="Device:R", footprint=R0402, mpn="UNI-ROYAL 0402WGF0000TCE",
         pins={1: "VCORE", 2: "VDD"}, at=(29.8, 7.6, 90, "top"), group="Power",
         note="VDD current-measure link"),

]

# JLCPCB / LCSC part numbers, checked in stock on jlcpcb.com on 2026-12-14.
LCSC = {
    "J1": "C88360", "U2": "C90706", "U3": "C404027", "U4": "C2877864",
    "Y1": "C256001", "R1": "C138002",
    "R2": "C25741", "R5": "C25741", "R3": "C17168", "R4": "C17168",
    **{f"C{i}": "C1525" for i in (5, 6, 7, 8, 10, 11, 12, 13)},
    **{f"C{i}": "C52923" for i in (1, 2, 3, 4, 9)},
}

# Flags tell ERC these nets are fed from off the board or through the 0 ohm links.
POWER_NETS = ["GND", "VBAT", "VIO", "VDD", "IOVDD"]

NET_CLASSES = {
    "Power": dict(nets=["VBAT", "GND", "3V3", "VCORE", "VDD", "IOVDD", "VIO"], track=0.25, clearance=0.15),
}
