"""Aurora right-temple touchpad: parts, nets, electrodes and placement.

A 71 x 12 mm two-layer board, made as a flex (polyimide) for the frame or as
thin FR4 for the bench, that turns the outside of the right temple into a
small trackpad. It works as a mouse (cursor, tap to click, two-finger scroll)
and, in the OS's other mode, as swipe/tap navigation.

    x = 0 ........ 15 | 15.5 ..................................... 70.5 | 71
    controller zone   |  touch area, 55 mm long, 9 columns x 3 rows.       |
    (J1, U1, passives |  Rx rows and Tx column pieces on the top copper    |
     on the bottom,   |  (the side that faces the frame shell and the     |
     stiffener on top)|  finger); bottom copper: feed lines and jumpers   |

The x = 0 end goes towards the hinge. The touch side is the TOP layer: glue
that side to the inside of the temple shell (1 mm or less of plastic). Every
part is on the BOTTOM side, facing into the arm, so the board house assembles
one side only.

Sensor: single-layer mutual-capacitance grid driven by an Azoteq IQS7211E. 3 Rx rows x 9 Tx columns = 27 channels in 18 sensing cycles (the
chip has 13 sense pins, 42 channels and 21 cycles). Rows use RX2, RX3 and RX4,
so each Tx column needs two cycles (channels from RX0-3 and RX4-7 share a
cycle); RX0 is left free. The pin choice follows the routing: rows leave the
chip's top edge, columns its right and bottom edges. The OS side (os/kernel) writes the same map into
the chip at start-up.

This file is the single source of truth. `build.py` turns it into the KiCad
schematic, the PCB and the fabrication files.
"""

PROJECT = "aurora_temple_touchpad"
TITLE = "Aurora right-temple touchpad"
REV = "A"

BOARD_W = 71.0
BOARD_H = 12.0
BOARD_THICKNESS = 0.2       # flex with the stiffener; see README for FR4
CORNER_R = 0.6
EDGE_CLEARANCE = 0.3          # JLCPCB flex: copper to laser-cut edge
STIFFENER_X = 15.0          # FR4 stiffener on the top side covers x = 0 .. this

# ---------------------------------------------------------------------------
# Sensor geometry (mm, board coordinates: x along the temple, y down from the
# top edge of the temple)
# ---------------------------------------------------------------------------
CTRL_ZONE_X = 15.0           # controller zone is x < this
SENSE_X0 = 15.5              # touch area starts here ...
SENSE_LEN = 55.0             # ... and is this long
N_COLS = 9                   # Tx columns
COL_GAP = 0.4                # gap between neighbouring columns
BAND_Y0, BAND_Y1 = 0.35, 9.15  # electrodes span this height
# Rx rows: thin strips running the full length (top copper). Placed at 1/6,
# 3/6 and 5/6 of the band so every row sees the same Tx area on each side.
ROW_Y = tuple(round(BAND_Y0 + (BAND_Y1 - BAND_Y0) * f, 3) for f in (1 / 6, 3 / 6, 5 / 6))
ROW_W = 0.5                  # Rx strip width
ROW_GAP = 0.3                # Rx strip to Tx copper
# Tx columns: on the same (top) copper as the rows, so the Rx-Tx coupling is
# the fringe field along the strip edges, which a finger takes away. (On a
# 25 um flex, Rx stacked over Tx on the other layer would couple far too
# strongly through the polyimide.) Each column is 4 pieces between the rows,
# joined under each row by a short bottom-copper bridge with two vias.
BRIDGE_DX = -1.2             # bridge x offset from the column centre
FEED_DX = 1.2                # feed via x offset from the column centre
VIA_D, VIA_DRILL = 0.55, 0.3  # JLCPCB flex standard via
BRIDGE_W = 0.2
# Tx feed lines run in a band under the touch area on the bottom copper, one
# per column; line k (k = 0 nearest the hinge) is the one closest to the
# electrodes and ends at column k, so the lines never cross.
FEED_Y0 = 9.50
FEED_PITCH = 0.24
FEED_W = 0.12

COL_PITCH = SENSE_LEN / N_COLS


def col_x(k):
    """Centre x of Tx column k."""
    return SENSE_X0 + COL_PITCH * (k + 0.5)


# IQS7211E sense-pin assignment. Keep in step with
# os/kernel/drivers/input/misc/aurora_iqs7211e.h (AURORA_TP_RX_MAP/TX_MAP).
ROW_PINS = (2, 3, 4)                         # RX2, RX3, RX4 -> rows 1..3 (top to bottom)
COL_PINS = (5, 6, 7, 8, 9, 10, 11, 12, 1)    # TX5..TX12, TX1 -> columns 1..9 (1 at the hinge end)

R0402 = "Resistor_SMD:R_0402_1005Metric"
C0402 = "Capacitor_SMD:C_0402_1005Metric"

# ---------------------------------------------------------------------------
# J1: 6-pin JST SH (1.0 mm). Pins 1-4 follow the Qwiic/STEMMA QT order, so a
# Qwiic cable plugged into pins 1-4 already gives power and I2C.
# VDD is the host's I/O rail: 1.8 V on the QCS8550 kit, 3.3 V on a Pico.
# ---------------------------------------------------------------------------
J1_PINS = {1: "GND", 2: "VDD", 3: "SDA", 4: "SCL", 5: "RDY_N", 6: "GND", "MP": "GND"}

U1_PINS = {
    1: "VDD", 2: "VREGD", 3: "GND", 4: "VREGA",
    18: "SCL", 19: "SDA", 20: "RDY_N", 21: "GND",
}
for _i, _p in enumerate(ROW_PINS):
    U1_PINS[5 + _p] = f"ROW{_i + 1}_R"       # through a 470 ohm series resistor
for _i, _p in enumerate(COL_PINS):
    U1_PINS[5 + _p] = f"COL{_i + 1}"
# pin 5 (RX0/TX0) is not used

C100P = "Samsung CL05C101JB5NNNC"   # LCSC C1546  (JLCPCB Basic)
C2U2 = "Samsung CL05A225MQ5NSNC"    # LCSC C12530 (JLCPCB Basic)
C4U7 = "Samsung CL05A475MP5NRNC"    # LCSC C23733 (JLCPCB Basic)
R4K7 = "UNI-ROYAL 0402WGF4701TCE"   # LCSC C25900 (JLCPCB Basic)
R470 = "UNI-ROYAL 0402WGF4700TCE"   # LCSC C25117 (JLCPCB Basic)


def part(ref, value, symbol, footprint, mpn, pins, x, y, rot=0, group="Controller", note=None):
    d = dict(ref=ref, value=value, symbol=symbol, footprint=footprint, mpn=mpn,
             pins=pins, at=(x, y, rot, "bottom"), group=group)
    if note:
        d["note"] = note
    return d


PARTS = [
    part("J1", "SM06B-SRSS-TB", "Connector_Generic_MountingPin:Conn_01x06_MountingPin",
         "Connector_JST:JST_SH_SM06B-SRSS-TB_1x06-1MP_P1.00mm_Horizontal",
         "JST SM06B-SRSS-TB(LF)(SN)", J1_PINS, 3.7, 6.0, 90, group="Link",
         note="To the host: GND, VDD (1.8-3.3 V), SDA, SCL, RDY/MCLR, GND"),
    part("U1", "IQS7211E", "Aurora:IQS7211E_QFN20",
         "Package_DFN_QFN:VQFN-20-1EP_3x3mm_P0.4mm_EP1.7x1.7mm",
         "Azoteq IQS7211E001QNR", U1_PINS, 11.3, 5.6, 180,
         note="Trackpad controller, I2C address 0x56"),
    part("C1", "4.7u", "Device:C", C0402, C4U7, {1: "VDD", 2: "GND"}, 7.9, 8.2, 0),
    part("C2", "100p", "Device:C", C0402, C100P, {1: "VDD", 2: "GND"}, 7.9, 7.2, 0),
    part("C3", "2.2u", "Device:C", C0402, C2U2, {1: "VREGA", 2: "GND"}, 7.9, 4.7, 0),
    part("C4", "2.2u", "Device:C", C0402, C2U2, {1: "VREGD", 2: "GND"}, 7.9, 5.95, 0),
    part("R1", "4.7k", "Device:R", R0402, R4K7, {1: "VDD", 2: "SDA"}, 7.6, 9.6, 90, group="I2C pull-ups"),
    part("R2", "4.7k", "Device:R", R0402, R4K7, {1: "VDD", 2: "SCL"}, 8.6, 9.6, 90, group="I2C pull-ups"),
    part("R3", "4.7k", "Device:R", R0402, R4K7, {1: "VDD", 2: "RDY_N"}, 9.6, 9.6, 90, group="I2C pull-ups"),
    part("R4", "470", "Device:R", R0402, R470, {1: "ROW1_R", 2: "ROW1"}, 13.4, 0.9, 180, group="Rx series"),
    part("R5", "470", "Device:R", R0402, R470, {1: "ROW2_R", 2: "ROW2"}, 13.4, 1.9, 180, group="Rx series"),
    part("R6", "470", "Device:R", R0402, R470, {1: "ROW3_R", 2: "ROW3"}, 12.8, 2.9, 180, group="Rx series"),
]

# ---------------------------------------------------------------------------
# Hand-placed routes for the 12 sense lines between U1 and the touch area.
# These are fixed (locked); Freerouting only routes power and I2C around them.
# They assume U1 at (11.3, 5.6) rotated 180 on the bottom side and R4-R6 where
# they are above: move those and these points must move with them.
#   Columns: pins on U1's right edge run right to their own vertical "lane",
#   then down into their feed line; the top-right pin (COL1) takes the
#   outermost lane, bottom-edge pins go straight down. COL9 leaves the top-left
#   pin, drops through a via and runs down the top copper.
#   Rows: U1's top-edge pins go up to R4-R6, then through vias to the top
#   copper and into the Rx strips.
# ---------------------------------------------------------------------------
FEED_LANE_X = {1: 13.6, 2: 13.36, 3: 13.12, 4: 12.88, 5: 12.64, 6: 12.40, 7: 11.1, 8: 10.7, 9: 10.2}


def feed_y(col):
    return FEED_Y0 + (col - 1) * FEED_PITCH


HAND_ROUTES = [  # (net, layer, [points])
    ("COL1", "B.Cu", [(11.1, 4.15), (11.1, 3.7), (FEED_LANE_X[1], 3.7), (FEED_LANE_X[1], feed_y(1))]),
    ("COL7", "B.Cu", [(11.1, 7.05), (11.1, feed_y(7))]),
    ("COL8", "B.Cu", [(10.7, 7.05), (10.7, feed_y(8))]),
    ("COL9", "B.Cu", [(9.5, 4.15), (9.2, 3.1)]),
    ("COL9", "F.Cu", [(9.2, 3.1), (9.2, 10.4), (FEED_LANE_X[9], feed_y(9))]),
    ("ROW1_R", "B.Cu", [(9.9, 4.15), (9.9, 0.9), (11.91, 0.9)]),
    ("ROW2_R", "B.Cu", [(10.3, 4.15), (10.3, 1.9), (11.91, 1.9)]),
    ("ROW3_R", "B.Cu", [(10.7, 4.15), (10.7, 2.9), (11.31, 2.9)]),
    ("ROW1", "B.Cu", [(12.89, 0.9), (14.1, 0.9)]),
    ("ROW2", "B.Cu", [(12.89, 1.9), (13.6, 1.9)]),
    ("ROW3", "B.Cu", [(12.29, 2.9), (13.0, 2.9)]),
    ("ROW1", "F.Cu", [(14.1, 0.9), (14.1, ROW_Y[0]), (SENSE_X0 + 0.3, ROW_Y[0])]),
    ("ROW2", "F.Cu", [(13.6, 1.9), (13.6, ROW_Y[1]), (SENSE_X0 + 0.3, ROW_Y[1])]),
    ("ROW3", "F.Cu", [(13.0, 2.9), (13.0, ROW_Y[2]), (SENSE_X0 + 0.3, ROW_Y[2])]),
]
for _c, _py in zip(range(2, 7), (4.8, 5.2, 5.6, 6.0, 6.4)):   # U1 pins 11-15
    HAND_ROUTES.append((f"COL{_c}", "B.Cu", [(11.75, _py), (FEED_LANE_X[_c], _py), (FEED_LANE_X[_c], feed_y(_c))]))
HAND_VIAS = [("COL9", 9.2, 3.1), ("COL9", FEED_LANE_X[9], feed_y(9)),
             ("ROW1", 14.1, 0.9), ("ROW2", 13.6, 1.9), ("ROW3", 13.0, 2.9)]

# The points above are drawn for U1 at x = 10.3; shift them with it.
_DX = 1.0
FEED_LANE_X = {k: v + _DX for k, v in FEED_LANE_X.items()}
HAND_ROUTES = [(n, l, [(x + _DX if x < SENSE_X0 - 0.5 else x, y) for x, y in pts]) for n, l, pts in HAND_ROUTES]
HAND_VIAS = [(n, x + _DX, y) for n, x, y in HAND_VIAS]

# Sense electrodes: copper pads with no solder-mask opening (the coverlay
# covers them), left out of the BOM and placement files. All on the top copper.
ELECTRODES = []
for _i, _y in enumerate(ROW_Y):
    ELECTRODES.append(dict(
        ref=f"E{_i + 1}", net=f"ROW{_i + 1}", layer="F.Cu",
        rects=[(SENSE_X0, _y - ROW_W / 2, SENSE_X0 + SENSE_LEN - 0.2, _y + ROW_W / 2)],
        label=f"Rx row {_i + 1} (IQS7211E RX{ROW_PINS[_i]})"))

_edges = [BAND_Y0] + [y for r in ROW_Y for y in (r - ROW_W / 2 - ROW_GAP, r + ROW_W / 2 + ROW_GAP)] + [BAND_Y1]
COL_PIECES_Y = [(_edges[2 * i], _edges[2 * i + 1]) for i in range(len(ROW_Y) + 1)]
SENSOR_BRIDGES = []          # (net, x, y_via_above, y_via_below): bottom-copper jumper under a row
FEED_VIAS = []               # (net, x, y): where each feed line comes up into its column
for _k in range(N_COLS):
    _x = col_x(_k)
    _w = (COL_PITCH - COL_GAP) / 2
    _net = f"COL{_k + 1}"
    ELECTRODES.append(dict(
        ref=f"E{_k + 4}", net=_net, layer="F.Cu",
        rects=[(_x - _w, a, _x + _w, b) for a, b in COL_PIECES_Y],
        label=f"Tx column {_k + 1} (IQS7211E TX{COL_PINS[_k]})"))
    for (a0, a1), (b0, b1) in zip(COL_PIECES_Y, COL_PIECES_Y[1:]):
        SENSOR_BRIDGES.append((_net, _x + BRIDGE_DX, round(a1 - 0.45, 3), round(b0 + 0.45, 3)))
    FEED_VIAS.append((_net, _x + FEED_DX, round(COL_PIECES_Y[-1][0] + 0.45, 3)))

for _e in ELECTRODES:
    _xs = [r[0] for r in _e["rects"]] + [r[2] for r in _e["rects"]]
    _ys = [r[1] for r in _e["rects"]] + [r[3] for r in _e["rects"]]
    _e["center"] = ((min(_xs) + max(_xs)) / 2, (min(_ys) + max(_ys)) / 2)
    PARTS.append(dict(ref=_e["ref"], value=_e["net"], symbol="Connector:TestPoint",
                      footprint="", mpn="copper electrode", pins={1: _e["net"]},
                      at=(_e["center"][0], _e["center"][1], 0, "top"),
                      group="Sensor", in_bom=False, electrode=_e, note=_e["label"]))

# JLCPCB / LCSC part numbers. Passives are JLCPCB Basic parts (no loading
# fee). U1 and J1 are Extended parts; see README for stock and fallbacks.
LCSC = {
    "U1": "C20179547", "J1": "C160405",
    "C1": "C23733", "C2": "C1546", "C3": "C12530", "C4": "C12530",
    "R1": "C25900", "R2": "C25900", "R3": "C25900",
    "R4": "C25117", "R5": "C25117", "R6": "C25117",
}

POWER_NETS = ["GND", "VDD"]

NET_CLASSES = {
    "Power": dict(nets=["GND", "VDD", "VREGA", "VREGD"], track=0.2, clearance=0.12),
}
DEFAULT_TRACK = 0.12
DEFAULT_CLEARANCE = 0.12
