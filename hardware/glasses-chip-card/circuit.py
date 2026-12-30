"""The card's netlist, and which nets cross the plug to the main board.

    python3 circuit.py        checks the netlist and lists the plug's signals

ORDER=near puts every signal on the plug pin nearest to where it starts. ORDER=mixed puts them in a random order (mixed2, mixed3 and so on in others).
The real order has to copy Beacon's module, so both are only tests of whether the card can be wired at all.
"""
import csv
import os
import random

HERE = os.path.dirname(os.path.abspath(__file__))
IO = "+1V8"
RAIL = {"VSS": "GND", "VDD": "+1V2", "VDDIO_MEM": IO, "VDDIO_EMMC": IO, "VDDIO_MODEM": IO, "VDDIO_FRONT": IO, "VDDIO_SYS": IO, "VDD_USB": "+3V0"}
OPEN = {"MEM_CK_N", "GPIO28", "GPIO29", "GPIO30"}
NAMES = {"GPIO26": "ID0", "GPIO27": "ID1"}
BALLS = list(csv.DictReader(open(os.path.join(HERE, "..", "glasses-main-board", "pins.csv"))))
CHIP = {b["ball"]: RAIL.get(b["name"], NAMES.get(b["name"], b["name"])) for b in BALLS if b["name"] not in OPEN}
DQ = {"D3": "0", "D2": "1", "C4": "2", "D4": "3", "D5": "4", "E3": "5", "E2": "6", "E1": "7"}


def ram(cs):
    p = {b: "MEM_DQ" + n for b, n in DQ.items()}
    p.update({"A3": cs, "A4": "MEM_RST_N", "B1": "GND", "B2": "MEM_CK", "B3": "GND", "B4": IO, "C1": "GND", "C3": "MEM_RWDS", "D1": IO, "E4": IO, "E5": "GND"})
    return p


NETS = {
    "U1": CHIP,
    "U2": ram("MEM_CS0_N"),
    "U3": ram("MEM_CS1_N"),
    "U4": {"A3": "EMMC_D0", "A4": "EMMC_D1", "A5": "EMMC_D2", "B2": "EMMC_D3", "B3": "EMMC_D4", "B4": "EMMC_D5", "B5": "EMMC_D6", "B6": "EMMC_D7",
           "M5": "EMMC_CMD", "M6": "EMMC_CLK", "K5": "EMMC_RST_N", "C2": "EMMC_VDDI",
           "E6": "+3V0", "F5": "+3V0", "J10": "+3V0", "K9": "+3V0", "C6": IO, "M4": IO, "N4": IO, "P3": IO, "P5": IO,
           **{b: "GND" for b in "A6 E7 G5 H10 J5 K8 C4 N2 N5 P4 P6".split()}},
    # TC358746AXBG, figure 3.1 of its datasheet (2020). J8, J9 and H8 were read from text: check them against the drawing.
    # MSEL low: MIPI in, parallel out. CS low: on. Its clock input takes 6 to 40 MHz, so it gets the camera clock, not the 48 MHz one.
    "U5": {"E8": "MIPI_CP", "E9": "MIPI_CN", "G8": "MIPI_D0P", "G9": "MIPI_D0N", "F8": "MIPI_D1P", "F9": "MIPI_D1N",
           **dict(zip("H6 J6 H5 J5 H4 J4 H3 J3".split(), ("CAM_D%d" % n for n in range(8)))),
           "H7": "CAM_PCLK", "J9": "CAM_HREF", "J8": "CAM_VSYNC", "J7": "CAM_XCLK", "B8": "CAM_RST_N", "B7": "CAM_SDA", "A7": "CAM_SCL",
           **{b: "+1V2" for b in "B1 E3 H1 C7 E7".split()}, **{b: IO for b in "B9 G3 G6 G7".split()},
           **{b: "GND" for b in "A8 H9 A1 A9 C3 C4 C5 C6 D3 D7 E1 E2 F1 F2 F3 F7 G4 G5 J1".split()}},
    "Y1": {"1": IO, "2": "GND", "3": "CLK48", "4": IO},
    "U7": {"1": "GND", "2": "RST_N", "3": IO},
    "U8": {"1": "GND", "2": "SW_1V8", "3": "VCARD", "4": "VCARD", "5": "FB_1V8"},
    "U9": {"1": "GND", "2": "SW_1V2", "3": "VCARD", "4": "VCARD", "5": "FB_1V2"},
    "U6": {"1": "+3V0", "3": "GND", "4": "VCARD", "6": "VCARD", "7": "GND"},
    "L1": {"1": "SW_1V8", "2": IO},
    "L3": {"1": "SW_1V2", "2": "+1V2"},
}

SMALL = []                                        # (value, size, net 1, net 2, near this pin, side)


def c(value, net, *near, size="0201", side="FB"):
    SMALL.extend((value, size, net, "GND", n, side) for n in near)


def r(value, a, b, near, side="FB"):
    SMALL.append((value, "0201", a, b, near, side))


r("200k", IO, "FB_1V8", "U8.5")
r("100k", "FB_1V8", "GND", "U8.5")
r("200k", "+1V2", "FB_1V2", "U9.5")
r("200k", "FB_1V2", "GND", "U9.5")
c("10u", "VCARD", "U8.3", "U9.3", size="0402")
c("10u", IO, "L1.2", size="0402")
c("10u", "+1V2", "L3.2", "L3.2", size="0402")
c("2.2u", "+3V0", "U6.1", size="0402")
c("1u", "VCARD", "U6.6")
c("1u", IO, "U2.B4", "U3.B4")
c("1u", "+1V2", "U1.F6", "U1.F10", "U1.K6", "U1.K10", "U1.G11", "U1.L7")
c("100n", IO, "U1.C4", "U1.C8", "U1.C12", "U1.P5", "U1.P9", "U1.G14", "U1.N14", "U1.H3")
c("100n", "+3V0", "U1.P13")
c("100n", IO, "U5.B9", "U5.G3", "Y1.4")
c("100n", "+1V2", "U5.C7", "U5.H1")
c("100n", IO, "U7.3")
c("1u", "EMMC_VDDI", "U4.C2")
c("1u", IO, "U4.N4")
c("1u", "+3V0", "U4.K9")
for n in range(1, 8):                             # D0 and CMD need them; the chip has no pull-ups of its own yet
    r("47k", "EMMC_D%d" % n, IO, "U4." + {1: "A4", 2: "A5", 3: "B2", 4: "B3", 5: "B4", 6: "B5", 7: "B6"}[n])
r("47k", "EMMC_D0", IO, "U4.A3")
r("10k", "EMMC_CMD", IO, "U4.M5")
r("4.7k", "CAM_SDA", IO, "U5.B7")
r("4.7k", "CAM_SCL", IO, "U5.A7")
r("0R", "ID0", "GND", "J1.1")                     # this link says "our chip"; ID1 stays open
r("15k", "USB_DP", "GND", "U1.T13")
r("15k", "USB_DM", "GND", "U1.R13")
r("100k", "BOOT0", "GND", "U1.A6")
r("100k", "BOOT1", "GND", "U1.B6")
r("10k", "JTAG_TRST_N", "GND", "U1.A12")
# The chip's pads have no pull resistors inside (package.md, "The pads"). JTAG_TMS and JTAG_TDI (up) and JTAG_TCK (down)
# get theirs on the main board, because this card is full.
TEST = {}

POWER = {"+1V2", IO, "+3V0", "VCARD", "SW_1V8", "SW_1V2", "EMMC_VDDI"}
FIXED = {"GND", "+1V8", "+1V2", "SW_1V8", "SW_1V2", "VCARD"}

# ---- the plug
ends = {}
for ref, pins in NETS.items():
    for n in set(pins.values()):
        ends.setdefault(n, set()).add(ref)
MIPI = ["GND", "MIPI_CP", "MIPI_CN", "GND", "MIPI_D0P", "MIPI_D0N", "GND", "MIPI_D1P", "MIPI_D1N", "GND"]
USB = ["GND", "USB_DP", "USB_DM", "GND"]
INSIDE = {n for n, e in ends.items() if "U1" in e and len(e) > 1}
# The camera's own control lines go to the sensor as well as to the bridge.
SIGNALS = sorted({n for n in CHIP.values() if n not in RAIL.values() and n not in INSIDE and n not in USB} | {"CAM_SDA", "CAM_SCL", "CAM_XCLK", "CAM_RST_N"})


def plug(order):
    """100 pins on each plug: [top row, bottom row] from left to right."""
    from parts import PARTS
    rows = {(j, k): [None] * 50 for j in ("J1", "J2") for k in (0, 1)}
    spot = lambda j, k, i: (PARTS[j][4] - 9.8 + 0.4 * i, PARTS[j][5] + (1.355 if k else -1.355))
    near = order == "near"
    for net, i0 in ((MIPI, 40 if near else 0), (USB, 26 if near else 45)):       # pairs stay side by side
        row = rows["J2", 0]
        row[i0:i0 + len(net)] = net
    for key in (("J1", 1), ("J2", 1)):                                          # the supply, near the converters
        for i in range(44, 48):
            rows[key][i] = "VCARD"
    for row in rows.values():
        for i in range(0, 50, 5):
            row[i] = row[i] or "GND"
    free = [(j, k, i) for (j, k), row in rows.items() for i in range(50) if row[i] is None]
    x0, y0 = PARTS["U1"][4:6]
    ball = {CHIP[b["ball"]]: (x0 + float(b["x_mm"]), y0 + float(b["y_mm"])) for b in BALLS if b["ball"] in CHIP}
    rng = random.Random(1 if near else order)     # mixed, mixed2, mixed3 ... each give another order
    pick = rng.sample(free, len(SIGNALS))
    if near:                                      # swap until the straight lines are as short as they get
        far = lambda n, s: (ball[n][0] - spot(*s)[0]) ** 2 + (ball[n][1] - spot(*s)[1]) ** 2
        slots = pick + [s for s in free if s not in pick]
        cost = lambda i: far(SIGNALS[i], slots[i]) if i < len(SIGNALS) else 0
        better = True
        while better:
            better = False
            for a in range(len(SIGNALS)):
                for b in range(a + 1, len(slots)):
                    was = cost(a) + cost(b)
                    slots[a], slots[b] = slots[b], slots[a]
                    if cost(a) + cost(b) < was - 1e-9:
                        better = True
                    else:
                        slots[a], slots[b] = slots[b], slots[a]
        pick = slots[:len(SIGNALS)]
    for n, (j, k, i) in zip(SIGNALS, pick):
        rows[j, k][i] = n
    return {j: tuple([n or "NC" for n in rows[j, k]] for k in (0, 1)) for j in ("J1", "J2")}


ROWS = plug(os.environ.get("ORDER", "near"))


def check():
    """Nets with only one end."""
    e = {k: set(v) for k, v in ends.items()}
    for ref, rows in ROWS.items():
        for n in rows[0] + rows[1]:
            e.setdefault(n, set()).add(ref)
    for i, s in enumerate(SMALL):
        for n in s[2:4]:
            e.setdefault(n, set()).add("small%d" % i)
    return sorted(n for n, v in e.items() if len(v) < 2 and n != "NC")


if __name__ == "__main__":
    print("nets with one end:", check())
    print("signals across the plug: %d single, 3 MIPI pairs, 1 USB pair" % len(SIGNALS))
    print(" ".join(SIGNALS))
    used = [n for rows in ROWS.values() for r_ in rows for n in r_]
    print("pins: %d, ground %d, supply %d, free %d" % (len(used), used.count("GND"), used.count("VCARD"), used.count("NC")))
