"""The circuit: which pin of which part is on which net. This file is the netlist.

Pin numbers come from the datasheets listed in README.md. The chip's own pins come from pins.csv (g1/rev1/docs).
A pin that is not listed here is left open, and place.py prints how many there are per part.
"""
import csv
import os

HERE = os.path.dirname(os.path.abspath(__file__))
IO = "+1V8"                                    # every pad supply of the chip except USB

# ---- the chip: ball name -> net
RAIL = {"VSS": "GND", "VDD": "+1V2", "VDDIO_MEM": IO, "VDDIO_EMMC": IO, "VDDIO_MODEM": IO, "VDDIO_FRONT": IO, "VDDIO_SYS": IO, "VDD_USB": "+3V0"}
OPEN = {"MEM_CK_N", "GPIO26", "GPIO27", "GPIO28", "GPIO29", "GPIO30"}
BALLS = list(csv.DictReader(open(os.path.join(HERE, "pins.csv"))))
CHIP = {b["ball"]: RAIL.get(b["name"], b["name"]) for b in BALLS if b["name"] not in OPEN}

DQ = {"D3": "0", "D2": "1", "C4": "2", "D4": "3", "D5": "4", "E3": "5", "E2": "6", "E1": "7"}


def ram(cs):
    p = {b: "MEM_DQ" + n for b, n in DQ.items()}
    p.update({"A3": cs, "A4": "MEM_RST_N", "B1": "GND", "B2": "MEM_CK", "B3": "GND", "B4": IO, "C1": "GND", "C3": "MEM_RWDS",
              "D1": IO, "E4": IO, "E5": "GND"})
    return p                                  # CK# (B1) is tied low: the clock is single ended


NETS = {
    "U1": CHIP,
    "U2": ram("MEM_CS0_N"),
    "U3": ram("MEM_CS1_N"),
    # eMMC, 153-ball JEDEC layout
    "U4": {"A3": "EMMC_D0", "A4": "EMMC_D1", "A5": "EMMC_D2", "B2": "EMMC_D3", "B3": "EMMC_D4", "B4": "EMMC_D5", "B5": "EMMC_D6", "B6": "EMMC_D7",
           "M5": "EMMC_CMD", "M6": "EMMC_CLK", "K5": "EMMC_RST_N", "C2": "EMMC_VDDI",
           "E6": "+3V0", "F5": "+3V0", "J10": "+3V0", "K9": "+3V0", "C6": IO, "M4": IO, "N4": IO, "P3": IO, "P5": IO,
           **{b: "GND" for b in "A6 E7 G5 H10 J5 K8 C4 N2 N5 P4 P6".split()}},
    # LTE modem; its VBAT comes straight from the battery because it can draw 2 A
    "U5": {**{str(n): "GND" for n in (1, 10, 27, 34, 36, 37, 40, 41, 45, 46, 47, 48, 70, 71, 72, 73, 88, 89, 90, 91, 92, 93, 94, 95)},
           "42": "VBAT", "43": "VBAT", "7": "PWRKEY", "15": "MODEM_RST", "17": "MODEM_TX", "18": "MODEM_RX", "19": "MODEM_DTR_N",
           "20": "MODEM_RI_N", "22": "MODEM_CTS_N", "23": "MODEM_RTS_N", "24": "MODEM_1V8", "25": "MODEM_STATUS", "35": "ANT",
           "59": "USB_P", "60": "USB_N", "61": "VSYS", "82": "MODEM_BOOT", "11": "SIM_IO", "12": "SIM_RST", "13": "SIM_CLK", "14": "SIM_VDD"},
    "Y1": {"1": IO, "2": "GND", "3": "CLK48", "4": IO},
    "U8": {"1": IO, "2": "GND", "3": "SW_1V8", "4": "VSYS", "5": "SW_3V0", "6": "GND", "7": "POWER_INT", "8": "POWER_OFF", "12": IO,
           "13": "I2C_SDA", "14": "I2C_SCL", "15": "PWR_BTN", "16": "VSET2", "17": "VSET1", "18": "BAT_NTC", "19": "VBAT", "20": "VSYS",
           "21": "VBUS", "22": "VBUS_OUT", "23": "CC1", "24": "CC2", "32": "+3V0", "33": "GND"},
    "U9": {"1": "GND", "2": "SW_1V2", "3": "VSYS", "4": "VSYS", "5": "FB_1V2"},
    "U6": {"1": "CAM_2V8", "3": "GND", "4": "CAM_PWR_EN", "6": "VSYS", "7": "GND"},
    "U7": {"1": "GND", "2": "RST_N", "3": IO},
    "U10": {"1": "GND", "3": "SIM_IO", "6": "SIM_CLK", "7": "SIM_RST", "8": "SIM_VDD"},
    "U11": {"1": "GND", "2": "GND", "3": "GND", "4": "GYRO_INT", "5": IO, "6": "GND", "7": "GND", "8": IO, "12": IO, "13": "I2C_SCL", "14": "I2C_SDA"},
    "U12": {"1": "SPK_DAT", "3": "GND", "4": "SPK_EN", "7": "VSYS", "8": "VSYS", "9": "SPK_P", "10": "SPK_N", "11": "GND", "14": "SPK_LRCLK",
            "15": "GND", "16": "SPK_BCLK", "17": "GND"},
    # two transistors: gate, source, drain (SOT-363 dual N-channel: S1 G1 D2 S2 G2 D1)
    "Q1": {"1": "GND", "2": "MODEM_PWRKEY", "3": "MODEM_RST", "4": "GND", "5": "MODEM_RESET", "6": "PWRKEY"},
    "D1": {"1": "PWR_BTN", "2": "KEY_POWER_N"},     # keeps the button's battery voltage away from the chip
    "J4": {"1": "ANT_OUT", "2": "GND"},
    "J3": {**{a + b: "GND" for a in "AB" for b in ("1", "12")}, **{a + b: "VBUS" for a in "AB" for b in ("4", "9")}, "A5": "CC1", "B5": "CC2", "SH": "GND"},
    "BT1": {"1": "VBAT", "2": "GND"},
}
for sw, net in zip("SW1 SW2 SW3 SW4 SW5 SW6".split(), "PWR_BTN KEY_VOL_UP_N KEY_VOL_DOWN_N KEY_HOME_N KEY_BACK_N KEY_ENTER_N".split()):
    NETS[sw] = {"1": net, "2": "GND"}

# ---- flex connectors. J1 is ordered like the chip's left side so the lines do not cross; J2 likewise.
_top = ["GND", "VSYS", "DISP_SCK", "DISP_D0", "DISP_D2", "DISP_RST_N", "GND", "MIC_CLK", "CAM_PWR", "CAM_SCL", "CAM_XCLK", "GND", "CAM_PCLK", "GND",
        "CAM_VSYNC", "CAM_D7", "CAM_D5", "CAM_D3", "CAM_D1", "GND"]
_bot = ["VSYS", "+1V8", "DISP_CS_N", "DISP_D1", "DISP_D3", "DISP_TE", "+1V8", "MIC_DAT", "CAM_RST_N", "CAM_SDA", "GND", "CAM_2V8", "CAM_2V8", "GND",
        "CAM_HREF", "CAM_D6", "CAM_D4", "CAM_D2", "CAM_D0", "+3V0"]
_top[8] = "GND"
J1_ROWS = (_top, _bot)
J2_ROWS = (["VBAT", "VBAT", "VBAT", "GND", "I2C_SCL", "I2C_SDA", "TOUCH_INT", "GND", "SPK_P", "SPK_P"],
           ["GND", "GND", "GND", "BAT_NTC", "+1V8", "GPIO25", "GND", "GND", "SPK_N", "SPK_N"])

ROWS = {"J1": J1_ROWS, "J2": J2_ROWS}

# ---- small parts: (value, size, net 1, net 2, placed near this pin, side)
SMALL = []


def c(value, net, *near, size="0402", side="B"):
    SMALL.extend((value, size, net, "GND", n, side) for n in near)


def r(value, a, b, near, size="0402", side="B"):
    SMALL.append((value, size, a, b, near, side))


# Placed in this order, so the power parts get the spots next to their pins.
c("10u", "VSYS", "U8.4", "U8.20", "U9.3", "U12.7")
c("10u", "VBAT", "U8.19")
c("10u", "VBUS", "U8.21")
c("1u", "VBUS_OUT", "U8.22")
c("10u", IO, "L1.2")
c("10u", "+3V0", "L2.2")
c("100n", IO, "U8.12")
c("1u", "+1V2", "U1.F6", "U1.F10", "U1.G7", "U1.G11", "U1.K6", "U1.L9", "U1.K10", "U1.L7")
c("10u", "+1V2", "U1.H8", "U1.J11")
c("100n", IO, "U1.C4", "U1.C8", "U1.C12", "U1.P5", "U1.P9", "U1.C14", "U1.G14", "U1.J14", "U1.N14", "U1.P11", "U1.D3", "U1.H3", "U1.M3")
c("10u", IO, "U1.E14", "U1.K3")
c("100n", "+3V0", "U1.P13")
c("1u", IO, "U2.B4", "U2.D1", "U3.B4", "U3.D1")
c("1u", "EMMC_VDDI", "U4.C2")
c("2.2u", IO, "U4.C6", "U4.N4")
c("2.2u", "+3V0", "U4.F5", "U4.K9")
for n in range(8):
    r("47k", "EMMC_D%d" % n, IO, "U4." + {0: "A3", 1: "A4", 2: "A5", 3: "B2", 4: "B3", 5: "B4", 6: "B5", 7: "B6"}[n])
r("10k", "EMMC_CMD", IO, "U4.M5")
c("100u", "VBAT", "@59.1,5.6", "@59.1,8.1", size="1206")
c("100n", "VBAT", "U5.42")
c("33p", "VBAT", "U5.43")
c("10p", "VBAT", "U5.43")
c("1u", "MODEM_1V8", "U5.24")
r("22R", "USB_P", "USB_DP", "U5.59")
r("22R", "USB_N", "USB_DM", "U5.60")
r("15k", "USB_DP", "GND", "U1.T13")
r("15k", "USB_DM", "GND", "U1.R13")
r("100k", "MODEM_PWRKEY", "GND", "Q1.2")
r("100k", "MODEM_RESET", "GND", "Q1.5")
r("0R", "ANT", "ANT_OUT", "U5.35")
c("DNP", "ANT", "U5.35")
c("DNP", "ANT_OUT", "J4.1")
c("100n", "SIM_VDD", "U10.8")
c("100n", IO, "Y1.4", "U7.3", "U11.8", "U11.5")
r("47k", "VSET1", "GND", "U8.17")
r("150k", "VSET2", "GND", "U8.16")
c("10u", "+1V2", "L3.2", "L3.2")
r("200k", "+1V2", "FB_1V2", "U9.5")
r("200k", "FB_1V2", "GND", "U9.5")
c("1u", "VSYS", "U6.6")
c("1u", "CAM_2V8", "U6.1")
r("100k", "CAM_PWR_EN", "GND", "U6.4")
c("100n", "VSYS", "U12.8")
r("4.7k", "I2C_SDA", IO, "U1.R3")
r("4.7k", "I2C_SCL", IO, "U1.T3")
r("4.7k", "CAM_SDA", IO, "U1.G2")
r("4.7k", "CAM_SCL", IO, "U1.G1")
for net, pin in (("KEY_POWER_N", "D1.2"), ("KEY_VOL_UP_N", "SW2.1"), ("KEY_VOL_DOWN_N", "SW3.1"), ("KEY_HOME_N", "SW4.1"), ("KEY_BACK_N", "SW5.1"), ("KEY_ENTER_N", "SW6.1")):
    r("47k", net, IO, pin)
r("100k", "BOOT0", "GND", "U1.A6")
r("100k", "BOOT1", "GND", "U1.B6")
r("10k", "JTAG_TRST_N", "GND", "U1.A12")
NETS["L1"] = {"1": "SW_1V8", "2": IO}
NETS["L2"] = {"1": "SW_3V0", "2": "+3V0"}
NETS["L3"] = {"1": "SW_1V2", "2": "+1V2"}

# Where each 0.7 mm test pad should sit. SD clock and console output go below the chip because its top edge is full.
# Test pads: SD card for the first start, console, debug, start-up choice, modem rescue
TEST = {"SD_SCK": "U1.T10", "SD_MISO": "U1.T9", "SD_MOSI": "U1.R9", "SD_CS_N": "U1.R10", "CON_TX": "U1.T8", "CON_RX": "U1.T7", "BOOT0": "U1.A6",
        "BOOT1": "U1.B6", "JTAG_TCK": "U1.A10", "JTAG_TMS": "U1.B10", "JTAG_TDI": "U1.A11", "JTAG_TDO": "U1.B11", "JTAG_TRST_N": "U1.A12",
        "MODEM_BOOT": "U5.82", "+1V8": "U1.T12", "GND": "U1.T6"}

POWER = {"+1V2", "+3V0", "VSYS", "VBAT", "VBUS", "CAM_2V8", "SW_1V8", "SW_3V0", "SW_1V2", "SPK_P", "SPK_N", "MODEM_1V8", "SIM_VDD", "VBUS_OUT", "EMMC_VDDI"}
FIXED = {"GND", "+1V8", "+1V2", "VBAT", "SW_1V8", "SW_3V0", "SW_1V2"}     # close.cpp leaves these alone


def check():
    """Every net needs two ends, and every signal ball of the chip must go somewhere."""
    ends = {}
    for ref, pins in NETS.items():
        for net in set(pins.values()):
            ends.setdefault(net, set()).add(ref)
    for ref, rows in (("J1", J1_ROWS), ("J2", J2_ROWS)):
        for net in rows[0] + rows[1]:
            ends.setdefault(net, set()).add(ref)
    for i, s in enumerate(SMALL):
        for net in s[2:4]:
            ends.setdefault(net, set()).add("small%d" % i)
    for net in TEST:
        ends.setdefault(net, set()).add("TP")
    return sorted(n for n, e in ends.items() if len(e) < 2)


if __name__ == "__main__":
    print("nets with one end:", check())
