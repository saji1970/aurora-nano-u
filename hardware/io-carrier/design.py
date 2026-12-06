"""Aurora glasses POC I/O carrier board: parts, nets and placement.

This file is the single source of truth. `build.py` turns it into the KiCad
schematic, the PCB, and the fabrication files.

The board sits in the right arm next to the ODM main board (route B in
docs/glasses-build-package.md) and carries the parts the ODM board does not:
buttons, fold sensor, privacy LED with its camera-rail load switch, skin
thermistors, the pogo charging pads with USB ESD protection, and the connector
for the temple touchpad flex (the IQS7211E touch controller sits on that flex,
next to its sensor pattern).

Coordinates: board origin is the top-left corner, x along the arm (mm),
y down. The ear end is x = 0, the hinge end (privacy LED) is x = BOARD_W.
Top side faces out of the arm; bottom side faces the head (thermistor, pogo pads).
"""

BOARD_W = 55.0
BOARD_H = 16.0
BOARD_THICKNESS = 0.8
CORNER_R = 2.0

TITLE = "Aurora glasses POC I/O carrier"
REV = "A"

# ---------------------------------------------------------------------------
# Parts. Each entry:
#   ref, value, symbol (lib:name), footprint (lib:name), MPN,
#   pins {pin number: net}, placement (x, y, rotation_deg, side), group
# Pins not listed are marked no-connect in the schematic.
# ---------------------------------------------------------------------------

FPC24 = "Connector_FFC-FPC:Hirose_FH12-24S-0.5SH_1x24-1MP_P0.50mm_Horizontal"
FPC6 = "Connector_FFC-FPC:Hirose_FH12-6S-0.5SH_1x06-1MP_P0.50mm_Horizontal"
R0402 = "Resistor_SMD:R_0402_1005Metric"
C0402 = "Capacitor_SMD:C_0402_1005Metric"
LED0603 = "LED_SMD:LED_0603_1608Metric"
KMR2 = "Button_Switch_SMD:SW_Push_1P1T_NO_CK_KMR2"

# Main connector to the ODM board, 24 pins at 0.5 mm.
J1_PINS = {
    1: "GND", 2: "VBUS", 3: "VBUS", 4: "GND",
    5: "USB_DP", 6: "USB_DN", 7: "GND", 8: "VBAT",
    9: "+1V8", 10: "CAM_2V8_IN", 11: "CAM_2V8_SW", 12: "CAM_PWR_EN",
    13: "TP_SDA", 14: "TP_SCL", 15: "TP_RDY", 16: "TP_RST",
    17: "PWR_KEY", 18: "CAM_KEY", 19: "VOL_UP", 20: "VOL_DN",
    21: "HALL_INT", 22: "NTC_SKIN", 23: "NTC_BATT", 24: "GND",
    "MP": "GND",
}

# Touchpad flex connector (IQS7211E + sensor on the flex), 6 pins.
J2_PINS = {1: "+1V8", 2: "TP_SDA", 3: "TP_SCL", 4: "TP_RDY", 5: "TP_RST", 6: "GND", "MP": "GND"}

PARTS = [
    # ---- connectors ----
    dict(ref="J1", value="FH12-24S-0.5SH", symbol="Connector_Generic_MountingPin:Conn_01x24_MountingPin",
         footprint=FPC24, mpn="Hirose FH12-24S-0.5SH(55)", pins=J1_PINS,
         at=(9.7, 11.9, 0, "top"), group="Connectors",
         note="To ODM main board (24-pin 0.5 mm FPC)"),
    dict(ref="J2", value="FH12-6S-0.5SH", symbol="Connector_Generic_MountingPin:Conn_01x06_MountingPin",
         footprint=FPC6, mpn="Hirose FH12-6S-0.5SH(55)", pins=J2_PINS,
         at=(26.0, 11.9, 0, "top"), group="Connectors",
         note="Temple touchpad flex (IQS7211E on flex)"),
    # Pogo charging pads, 2.5 mm pitch, on the underside at the ear end.
    *[dict(ref=f"TP{i+1}", value=net, symbol="Connector:TestPoint",
           footprint="TestPoint:TestPoint_Pad_D1.5mm", mpn="pad for Mill-Max magnetic pogo",
           pins={1: net}, at=(44.25 + 2.5 * i, 13.5, 0, "bottom"), in_bom=False, group="Pogo")
      for i, net in enumerate(["VBUS", "USB_DN", "USB_DP", "GND"])],

    # ---- USB ESD on the pogo data lines ----
    dict(ref="U1", value="USBLC6-2SC6", symbol="Power_Protection:USBLC6-2SC6",
         footprint="Package_TO_SOT_SMD:SOT-23-6", mpn="ST USBLC6-2SC6",
         pins={1: "USB_DP", 2: "GND", 3: "USB_DN", 4: "USB_DN", 5: "VBUS", 6: "USB_DP"},
         at=(47.0, 11.0, 0, "top"), group="Pogo"),
    dict(ref="C1", value="1u 25V", symbol="Device:C", footprint=C0402, mpn="GRM155R61E105KA12",
         pins={1: "VBUS", 2: "GND"}, at=(50.5, 11.0, 90, "top"), group="Pogo"),

    # ---- buttons (to GND, pulled up to 1V8; PWR_KEY uses the PMIC's own pull-up) ----
    dict(ref="SW1", value="PWR", symbol="Switch:SW_Push", footprint=KMR2, mpn="C&K KMR221GLFS",
         pins={1: "PWR_KEY", 2: "GND"}, at=(3.5, 2.3, 0, "top"), group="Buttons"),
    dict(ref="SW2", value="CAM", symbol="Switch:SW_Push", footprint=KMR2, mpn="C&K KMR221GLFS",
         pins={1: "CAM_KEY", 2: "GND"}, at=(9.7, 2.3, 0, "top"), group="Buttons"),
    dict(ref="SW3", value="VOL+", symbol="Switch:SW_Push", footprint=KMR2, mpn="C&K KMR221GLFS",
         pins={1: "VOL_UP", 2: "GND"}, at=(15.9, 2.3, 0, "top"), group="Buttons"),
    dict(ref="SW4", value="VOL-", symbol="Switch:SW_Push", footprint=KMR2, mpn="C&K KMR221GLFS",
         pins={1: "VOL_DN", 2: "GND"}, at=(22.1, 2.3, 0, "top"), group="Buttons"),
    dict(ref="R1", value="100k", symbol="Device:R", footprint=R0402, mpn="RC0402FR-07100KL",
         pins={1: "+1V8", 2: "CAM_KEY"}, at=(9.7, 5.6, 0, "top"), group="Buttons"),
    dict(ref="R2", value="100k", symbol="Device:R", footprint=R0402, mpn="RC0402FR-07100KL",
         pins={1: "+1V8", 2: "VOL_UP"}, at=(15.9, 5.6, 0, "top"), group="Buttons"),
    dict(ref="R3", value="100k", symbol="Device:R", footprint=R0402, mpn="RC0402FR-07100KL",
         pins={1: "+1V8", 2: "VOL_DN"}, at=(22.1, 5.6, 0, "top"), group="Buttons"),

    # ---- touch I2C pull-ups ----
    dict(ref="R4", value="2k2", symbol="Device:R", footprint=R0402, mpn="RC0402FR-072K2L",
         pins={1: "+1V8", 2: "TP_SDA"}, at=(25.0, 5.6, 0, "top"), group="Touch"),
    dict(ref="R5", value="2k2", symbol="Device:R", footprint=R0402, mpn="RC0402FR-072K2L",
         pins={1: "+1V8", 2: "TP_SCL"}, at=(27.2, 5.6, 0, "top"), group="Touch"),
    dict(ref="C2", value="1u", symbol="Device:C", footprint=C0402, mpn="GRM155R61A105KE15",
         pins={1: "+1V8", 2: "GND"}, at=(3.5, 5.6, 0, "top"), group="Touch"),

    # ---- fold / in-case Hall switch ----
    dict(ref="U2", value="DRV5032FB", symbol="Sensor_Magnetic:DRV5033FAxDBZ",
         footprint="Package_TO_SOT_SMD:SOT-23", mpn="TI DRV5032FBDBZR",  # DRV5033 symbol: same SOT-23 pinout (VCC, OUT, GND)
        
         pins={1: "+1V8", 2: "HALL_INT", 3: "GND"}, at=(36.0, 11.0, 0, "top"), group="Hall"),
    dict(ref="C3", value="100n", symbol="Device:C", footprint=C0402, mpn="GRM155R71C104KA88",
         pins={1: "+1V8", 2: "GND"}, at=(39.3, 11.0, 90, "top"), group="Hall"),
    dict(ref="R6", value="100k", symbol="Device:R", footprint=R0402, mpn="RC0402FR-07100KL",
         pins={1: "+1V8", 2: "HALL_INT"}, at=(40.9, 11.0, 90, "top"), group="Hall"),

    # ---- camera rail load switch + hard-wired privacy LED ----
    dict(ref="U3", value="TPS22917", symbol="Power_Management:TPS22917DBV",
         footprint="Package_TO_SOT_SMD:SOT-23-6", mpn="TI TPS22917DBVR",
         pins={1: "CAM_2V8_IN", 2: "GND", 3: "CAM_PWR_EN", 5: "CAM_2V8_SW", 6: "CAM_2V8_SW"},
         at=(28.5, 2.3, 0, "top"), group="Privacy"),
    dict(ref="C4", value="1u", symbol="Device:C", footprint=C0402, mpn="GRM155R61A105KE15",
         pins={1: "CAM_2V8_IN", 2: "GND"}, at=(31.8, 2.3, 90, "top"), group="Privacy"),
    dict(ref="C5", value="1u", symbol="Device:C", footprint=C0402, mpn="GRM155R61A105KE15",
         pins={1: "CAM_2V8_SW", 2: "GND"}, at=(33.4, 2.3, 90, "top"), group="Privacy"),
    dict(ref="R7", value="100k", symbol="Device:R", footprint=R0402, mpn="RC0402FR-07100KL",
         pins={1: "CAM_PWR_EN", 2: "GND"}, at=(29.6, 5.6, 0, "top"), group="Privacy"),
    # LED driven from VBAT by a transistor whose base is fed only by the
    # switched camera rail: whenever the camera has power, the LED is lit.
    dict(ref="Q1", value="MMBT3904", symbol="Transistor_BJT:MMBT3904",
         footprint="Package_TO_SOT_SMD:SOT-23", mpn="onsemi MMBT3904LT1G",
         pins={1: "LED_B", 2: "GND", 3: "LED_K"}, at=(38.2, 2.3, 0, "top"), group="Privacy"),
    dict(ref="R8", value="10k", symbol="Device:R", footprint=R0402, mpn="RC0402FR-0710KL",
         pins={1: "CAM_2V8_SW", 2: "LED_B"}, at=(35.0, 2.3, 90, "top"), group="Privacy"),
    dict(ref="R9", value="100k", symbol="Device:R", footprint=R0402, mpn="RC0402FR-07100KL",
         pins={1: "LED_B", 2: "GND"}, at=(41.6, 2.3, 90, "top"), group="Privacy"),
    dict(ref="R10", value="330", symbol="Device:R", footprint=R0402, mpn="RC0402FR-07330RL",
         pins={1: "VBAT", 2: "LED_A"}, at=(43.2, 2.3, 90, "top"), group="Privacy"),
    dict(ref="D1", value="White", symbol="Device:LED", footprint=LED0603, mpn="Lite-On LTW-C191TS5",
         pins={1: "LED_K", 2: "LED_A"}, at=(53.0, 2.3, 0, "top"), group="Privacy",
         note="Privacy LED, faces forward through the end piece"),

    # ---- skin and battery thermistors (read by the ODM PMIC ADC) ----
    dict(ref="RT1", value="10k NTC", symbol="Device:Thermistor_NTC", footprint=R0402,
         mpn="Murata NCP15XH103F03RC", pins={1: "NTC_SKIN", 2: "GND"},
         at=(12.0, 8.0, 0, "bottom"), group="Thermal", note="Skin side of the arm"),
    dict(ref="RT2", value="10k NTC", symbol="Device:Thermistor_NTC", footprint=R0402,
         mpn="Murata NCP15XH103F03RC", pins={1: "NTC_BATT", 2: "GND"},
         at=(2.5, 8.0, 0, "bottom"), group="Thermal", note="Ear end, against the battery"),
]

POWER_NETS = ["GND", "+1V8", "VBUS", "VBAT", "CAM_2V8_IN"]

# Net classes (KiCad defaults are fine for signals).
NET_CLASSES = {
    "Power": dict(nets=["VBUS", "VBAT", "GND"], track=0.3, clearance=0.15),
    "USB": dict(nets=["USB_DP", "USB_DN"], track=0.2, clearance=0.15),
}
