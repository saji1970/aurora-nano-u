"""Everything on the main board: real package, height, position. One place to change the packing.

Board frame: x runs from the hinge towards the ear, y from the top edge of the arm down, in mm.
Side F faces the outer wall of the left arm, side B faces the head.
"""
BOARD = (62.0, 17.0, 0.8)          # length, height, thickness
ARM_DEPTH = 5.6                    # slim arm, inside: 8.0 - 1.2 wall - 1.2 lid (glasses-frame/frame.py)
ARM_HEIGHT = 17.6                  # 20.0 - 2 x 1.2
MIN_AIR = 0.4                      # least total clearance left in the depth, wall to wall

L = "/usr/share/kicad/footprints/"

# ref: (library or None, footprint or (body x, body y, courtyard margin), height, side, x, y, rotation, what it is)
# "own" = drawn in place.py from the datasheet. "Assumed" sizes are marked.
PARTS = {
    "U1": ("Package_BGA", "TFBGA-256_13x13mm_Layout16x16_P0.8mm", 1.2, "F", 12.75, 8.5, 0, "Our RISC-V chip (package ASSUMED: 13 x 13 mm BGA)"),
    "U2": ("Package_BGA", "BGA-24_6x8mm_Layout5x5_P1.0mm", 1.0, "F", 24.85, 3.55, -90, "HyperRAM 64 MB, Infineon S80KS5122"),
    "U3": ("Package_BGA", "BGA-24_6x8mm_Layout5x5_P1.0mm", 1.0, "F", 38.3, 12.4, -90, "HyperRAM 64 MB, Infineon S80KS5122"),
    "U4": ("Package_BGA", "LFBGA-153_11.5x13mm_Layout14x14_P0.5mm", 0.8, "F", 38.26, 4.45, 90, "eMMC 8 GB, Kingston EMMC08G-CT32"),
    "U5": ("own", "modem", 2.4, "F", 52.6, 8.5, -90, "LTE modem, Quectel EG800Q"),
    "Y1": ("Oscillator", "Oscillator_SMD_SiT_PQFN-4Pin_2.0x1.6mm", 0.8, "F", 31.4, 1.6, 90, "48 MHz clock, SiT8008 1.8 V"),
    "U7": ("Package_TO_SOT_SMD", "SOT-23", 1.1, "F", 31.4, 5.15, 90, "Reset, TPS3839G18"),
    "J1": ("Connector_Hirose_DF40", "Hirose_DF40C-40DS-0.4V_2x20_P0.4mm", 1.5, "F", 2.5, 8.5, 90, "Flex to the front: camera, microLED projector, mics, privacy LED"),
    "J2": ("Connector_Hirose_DF40", "Hirose_DF40C-20DS-0.4V_2x10_P0.4mm", 1.5, "B", 2.6, 12.4, 90, "Flex to the right arm: touchpad, speaker, batteries"),
    "SW1": ("Button_Switch_SMD", "SW_SPST_EVQP7A", 1.35, "B", 6.0, 2.0, 180, "Power"),
    "SW2": ("Button_Switch_SMD", "SW_SPST_EVQP7A", 1.35, "B", 16.0, 2.0, 180, "Volume +"),
    "SW3": ("Button_Switch_SMD", "SW_SPST_EVQP7A", 1.35, "B", 26.0, 2.0, 180, "Volume -"),
    "SW4": ("Button_Switch_SMD", "SW_SPST_EVQP7A", 1.35, "B", 36.0, 2.0, 180, "Home"),
    "SW5": ("Button_Switch_SMD", "SW_SPST_EVQP7A", 1.35, "B", 46.0, 2.0, 180, "Back"),
    "SW6": ("Button_Switch_SMD", "SW_SPST_EVQP7A", 1.35, "B", 56.0, 2.0, 180, "Enter"),
    "J3": ("Connector_USB", "USB_C_Receptacle_Amphenol_12401948E412A", 1.2, "B", 26.97, 12.4, 0, "USB-C, sunk into a notch in the board"),
    "U8": ("Package_DFN_QFN", "QFN-32-1EP_5x5mm_P0.5mm_EP3.6x3.6mm", 0.85, "B", 38.5, 7.2, 180, "Charger, battery gauge, power button and rails, Nordic nPM1300"),
    "L1": ("Inductor_SMD", "L_0805_2012Metric", 1.0, "B", 36.6, 12.0, 180, "2.2 uH, 1.8 V rail"),
    "L2": ("Inductor_SMD", "L_0805_2012Metric", 1.0, "B", 40.35, 12.0, 180, "2.2 uH, 3.0 V rail"),
    "U9": ("Package_TO_SOT_SMD", "SOT-563", 0.6, "B", 20.0, 5.2, 0, "Core supply 1.2 V, TPS62A01"),
    "L3": ("Inductor_SMD", "L_0805_2012Metric", 1.0, "B", 19.5, 7.6, 0, "1 uH, core"),
    "U6": ("Package_SON", "WSON-6-1EP_2x2mm_P0.65mm_EP1x1.6mm", 0.8, "B", 6.0, 6.6, 0, "Camera supply 2.8 V, also feeds the privacy light, TLV75528"),
    "Q1": ("Package_TO_SOT_SMD", "SOT-363_SC-70-6", 1.1, "B", 45.6, 12.6, 0, "Modem power key and reset, dual N-channel"),
    "D1": ("Diode_SMD", "D_SOD-523", 0.7, "B", 11.0, 1.6, 90, "Power button to chip, BAT54 type"),
    "U10": ("Package_SON", "WSON-8-1EP_6x5mm_P1.27mm_EP3.4x4mm", 0.9, "B", 47.0, 7.6, 0, "eSIM (MFF2)"),
    "U11": ("Package_LGA", "Bosch_LGA-14_3x2.5mm_P0.5mm", 0.83, "B", 52.9, 6.9, 0, "Gyro and accelerometer, ST LSM6DSV16X"),
    "U12": ("Package_DFN_QFN", "TQFN-16-1EP_3x3mm_P0.5mm_EP1.23x1.23mm", 0.8, "B", 7.4, 12.4, 0, "Speaker amplifier, MAX98357A"),
    "J4": ("Connector_Coaxial", "U.FL_Hirose_U.FL-R-SMT-1_Vertical", 1.25, "B", 58.6, 13.6, 0, "LTE antenna cable"),
    "BT1": ("own", "battery pads", 0.3, "B", 54.6, 15.6, 0, "Solder pads for the left ear battery"),
}

# Datasheet body and margin where the library footprint has a bigger package or outline: (body x, body y, margin), unrotated
OUTLINE = {"U2": (6.0, 8.0, 0.5), "U3": (6.0, 8.0, 0.5), "U4": (7.5, 9.0, 0.5), "U5": (15.8, 17.7, 0.4), "BT1": (3.4, 1.8, 0.2)}

# The USB-C socket is 3.2 mm tall, so it sits in a notch and shows about 1.2 mm on both sides of the board.
# (x from, x to, y from) in the board frame; the notch runs down to the bottom edge.
NOTCH = {"J3": (22.4, 31.54, 9.3, 1.2)}

COLOUR = {"U1": "#2a78d6", "U5": "#eb6834", "J3": "#8a8d93", "J1": "#8a8d93", "J2": "#8a8d93", "J4": "#8a8d93",
          "U2": "#4a3aa7", "U3": "#4a3aa7", "U4": "#4a3aa7", "U8": "#1baf7a", "U9": "#1baf7a", "L1": "#1baf7a", "L2": "#1baf7a", "L3": "#1baf7a"}

# For place.py and route.py
NAME = "aurora-glasses-main"
REACH = 16                                  # furthest a small part may sit from its pin
ROOM, TIGHT = {}, {}                                   # small parts keep the usual room around them
HOLE_GAP = 0.2                              # factory limit from a via's hole to any other copper
MICRO = False                               # one kind of via, through the whole board
CORE = (6.2, 3.6, 19.3, 13.6)               # the +1V2 island in the battery layer
# Copper areas for the heavy currents (net, x0, y0, x1, y1), on every signal layer
POURS = [
    ("VBAT", 53.0, 0.3, 61.7, 16.7), ("VBAT", 0.3, 9.0, 6.0, 13.0), ("VBAT", 39.5, 3.0, 45.0, 6.8),
    ("VBUS", 24.0, 6.6, 44.0, 10.4), ("+1V2", 16.0, 3.0, 25.0, 9.0), ("VSYS", 33.0, 6.6, 37.5, 8.4),
]
