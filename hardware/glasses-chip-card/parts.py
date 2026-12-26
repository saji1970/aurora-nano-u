"""Our chip on a plug-in card: every part, its real package and its place.

x from the hinge towards the ear, y from the top edge down, in mm. Side F faces the outer wall of the arm.
Side B carries the two plugs and faces the main board. Size and plug places copy Beacon's W5+ module; the plug places
are read from its photo, so they stay a guess until its pin list is here.
"""
NAME = "aurora-chip-card"
BOARD = (27.0, 15.0, 0.8)
MAX_HEIGHT = {"F": 1.2, "B": 1.3}           # B: the plugged-in gap is 1.5 mm
NOTCH, CORE = {}, None
MICRO = True                                # laser holes in the outer layers, buried holes in the core
REACH = 14
HOLE_GAP = 0.19                             # buried hole to other copper
L = "/usr/share/kicad/footprints/"

# ref: (library, footprint, height, side, x, y, rotation, what it is)
PARTS = {
    "U1": ("Package_BGA", "TFBGA-256_13x13mm_Layout16x16_P0.8mm", 1.2, "F", 6.9, 7.5, 0, "Our RISC-V chip (package ASSUMED: 13 x 13 mm BGA)"),
    "U4": ("Package_BGA", "LFBGA-153_11.5x13mm_Layout14x14_P0.5mm", 0.8, "F", 17.8, 5.0, 0, "eMMC 8 GB, Kingston EMMC08G-CT32, 7.5 x 9 mm"),
    "U5": ("own", "camera bridge", 1.0, "F", 24.3, 6.6, 0, "MIPI camera to parallel, Toshiba TC358746AXBG"),
    "Y1": ("Oscillator", "Oscillator_SMD_SiT_PQFN-4Pin_2.0x1.6mm", 0.8, "F", 24.5, 2.0, 0, "48 MHz clock, SiT8008 1.8 V"),
    "U8": ("Package_TO_SOT_SMD", "SOT-563", 0.6, "F", 15.3, 11.3, 0, "1.8 V supply, TPS62A01"),
    "L1": ("Inductor_SMD", "L_0805_2012Metric", 1.0, "F", 15.7, 13.6, 0, "2.2 uH, 1.8 V"),
    "U9": ("Package_TO_SOT_SMD", "SOT-563", 0.6, "F", 19.3, 11.3, 0, "1.2 V supply, TPS62A01"),
    "L3": ("Inductor_SMD", "L_0805_2012Metric", 1.0, "F", 19.7, 13.6, 0, "1 uH, 1.2 V"),
    "U6": ("Package_SON", "WSON-6-1EP_2x2mm_P0.65mm_EP1x1.6mm", 0.8, "F", 23.5, 11.4, 0, "3.0 V supply, TLV75530"),
    "U2": ("Package_BGA", "BGA-24_6x8mm_Layout5x5_P1.0mm", 1.0, "B", 4.6, 7.5, 90, "HyperRAM 64 MB, Infineon S80KS5122"),
    "U3": ("Package_BGA", "BGA-24_6x8mm_Layout5x5_P1.0mm", 1.0, "B", 12.95, 7.5, 90, "HyperRAM 64 MB, Infineon S80KS5122"),
    "U7": ("Package_TO_SOT_SMD", "SOT-23", 1.1, "B", 19.1, 9.3, 0, "Reset, TPS3839G18"),
    "J1": ("Connector_Hirose_DF40", "Hirose_DF40C-100DP-0.4V_2x50-1MP_P0.4mm", 1.2, "B", 12.4, 1.95, 0, "Plug, top"),
    "J2": ("Connector_Hirose_DF40", "Hirose_DF40C-100DP-0.4V_2x50-1MP_P0.4mm", 1.2, "B", 12.4, 13.05, 0, "Plug, bottom"),
}
# datasheet body and margin where the library footprint is bigger
OUTLINE = {"U1": (13.0, 13.0, 0.05), "U2": (6.0, 8.0, 0.07), "U3": (6.0, 8.0, 0.07), "U4": (7.5, 9.0, 0.15), "U5": (4.5, 4.5, 0.15), "J1": (21.5, 3.4, 0.0), "J2": (21.5, 3.4, 0.0)}
ROOM = {"0201": (1.15, 0.6), "0402": (1.6, 0.8)}          # packed close, as in a phone
TIGHT = {"0201": (0.85, 0.3, 0.15), "0402": (1.3, 0.5, 0.15)}
POURS = [("VCARD", 14.2, 10.0, 25.0, 12.6), ("+1V2", 18.0, 11.0, 22.0, 14.7), ("+1V8", 14.0, 11.0, 18.0, 14.7)]
