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
# None = no library footprint: the body from the datasheet plus a margin. "Assumed" sizes are marked.
PARTS = {
    "U1": ("Package_BGA", "TFBGA-256_13x13mm_Layout16x16_P0.8mm", 1.2, "F", 12.75, 8.5, 0, "Our RISC-V chip (package ASSUMED: 13 x 13 mm BGA)"),
    "U2": (None, (8.0, 6.0, 0.5), 1.0, "F", 24.85, 3.55, 0, "HyperRAM 64 MB, Infineon S80KS5123"),
    "U3": (None, (8.0, 6.0, 0.5), 1.0, "F", 38.3, 12.4, 0, "HyperRAM 64 MB, Infineon S80KS5123"),
    "U4": (None, (9.0, 7.5, 0.5), 0.8, "F", 38.26, 4.45, 0, "eMMC 8 GB, Kingston EMMC08G-CT32"),
    "U5": (None, (17.7, 15.8, 0.4), 2.4, "F", 52.6, 8.5, 0, "LTE modem, Quectel EG800Q"),
    "U7": (None, (2.15, 2.55, 0.4), 0.6, "F", 31.5, 1.95, 0, "Display bridge, Lattice iCE40UP5K-UWG30 (not needed if the chip gets a QSPI display port)"),
    "Y1": (None, (2.0, 1.6, 0.3), 0.8, "F", 31.5, 4.9, 0, "Chip clock"),
    "J1": ("Connector_Hirose_DF40", "Hirose_DF40C-40DS-0.4V_2x20_P0.4mm", 1.5, "F", 2.5, 8.5, 90, "Flex to the front: camera, microLED projector, mics, privacy LED"),
    "J2": ("Connector_Hirose_DF40", "Hirose_DF40C-20DS-0.4V_2x10_P0.4mm", 1.5, "B", 2.6, 12.4, 90, "Flex to the right arm: touchpad, speaker, batteries"),
    "SW1": ("Button_Switch_SMD", "SW_SPST_EVQP7A", 1.35, "B", 6.0, 2.0, 180, "Power"),
    "SW2": ("Button_Switch_SMD", "SW_SPST_EVQP7A", 1.35, "B", 16.0, 2.0, 180, "Volume +"),
    "SW3": ("Button_Switch_SMD", "SW_SPST_EVQP7A", 1.35, "B", 26.0, 2.0, 180, "Volume -"),
    "SW4": ("Button_Switch_SMD", "SW_SPST_EVQP7A", 1.35, "B", 36.0, 2.0, 180, "Home"),
    "SW5": ("Button_Switch_SMD", "SW_SPST_EVQP7A", 1.35, "B", 46.0, 2.0, 180, "Back"),
    "SW6": ("Button_Switch_SMD", "SW_SPST_EVQP7A", 1.35, "B", 56.0, 2.0, 180, "Enter"),
    "J3": ("Connector_USB", "USB_C_Receptacle_Amphenol_12401948E412A", 1.2, "B", 26.97, 12.4, 0, "USB-C, sunk into a notch in the board"),
    "U8": ("Package_DFN_QFN", "QFN-32-1EP_5x5mm_P0.5mm_EP3.6x3.6mm", 0.85, "B", 38.5, 7.0, 0, "Charger, battery gauge, power button and rails, Nordic nPM1300"),
    "L1": (None, (2.0, 1.6, 0.3), 1.0, "B", 37.0, 11.4, 0, "Inductor, rail 1"),
    "L2": (None, (2.0, 1.6, 0.3), 1.0, "B", 40.0, 11.4, 0, "Inductor, rail 2"),
    "U9": ("Package_SON", "WSON-6_1.5x1.5mm_P0.5mm", 0.8, "B", 19.8, 5.2, 0, "Core supply 1.2 V"),
    "L3": (None, (2.5, 2.0, 0.3), 1.0, "B", 19.4, 7.7, 0, "Inductor, core"),
    "U10": (None, (6.0, 5.0, 0.4), 0.9, "B", 47.0, 7.6, 0, "eSIM (MFF2)"),
    "U11": ("Package_LGA", "Bosch_LGA-14_3x2.5mm_P0.5mm", 0.83, "B", 52.6, 6.8, 0, "Gyro and accelerometer, ST LSM6DSV16X"),
    "U12": (None, (3.0, 3.0, 0.4), 0.8, "B", 57.0, 6.6, 0, "Speaker amplifier, MAX98357A"),
    "U13": (None, (3.5, 2.5, 0.3), 0.6, "B", 45.8, 12.6, 0, "Level shifter, modem"),
    "U14": (None, (3.5, 2.5, 0.3), 0.6, "B", 37.2, 14.6, 0, "Level shifter, sensors and display"),
    "J4": ("Connector_Coaxial", "U.FL_Hirose_U.FL-R-SMT-1_Vertical", 1.25, "B", 58.6, 13.8, 0, "LTE antenna cable"),
}

# Small parts (0402 capacitors and resistors) placed automatically near what they serve: (near, side, count)
SMALL = [("U1", "B", 48), ("U2", "B", 3), ("U3", "B", 3), ("U4", "B", 8), ("U5", "B", 10), ("U8", "B", 14), ("U7", "B", 6), ("U12", "B", 4), ("U11", "B", 3)]
SMALL_FP = ("Capacitor_SMD", "C_0402_1005Metric", 0.55)
BULK = [("U5", "B", 2)]            # 1206 bulk capacitors for the modem's transmit peaks
BULK_FP = ("Capacitor_SMD", "C_1206_3216Metric", 1.6)

# The USB-C socket is 3.2 mm tall, so it sits in a notch and shows about 1.2 mm on both sides of the board.
# (x from, x to, y from) in the board frame; the notch runs down to the bottom edge.
NOTCH = {"J3": (22.4, 31.54, 9.3, 1.2)}

COLOUR = {"U1": "#2a78d6", "U5": "#eb6834", "J3": "#8a8d93", "J1": "#8a8d93", "J2": "#8a8d93", "J4": "#8a8d93",
          "U2": "#4a3aa7", "U3": "#4a3aa7", "U4": "#4a3aa7", "U8": "#1baf7a", "U9": "#1baf7a", "L1": "#1baf7a", "L2": "#1baf7a", "L3": "#1baf7a"}
