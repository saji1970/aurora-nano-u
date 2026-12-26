"""Aurora glasses demo board: parts, nets and placement.

One 100 x 80 mm board with every control and sensor of the glasses on it. It
plugs into a laptop by USB-C, with no driver, and shows up as a mouse
(touchpad), a keyboard (buttons), a webcam (camera) and a serial port (gyro
and lidar readings). It needs no Aurora-Nano-U chip to work, but has a place
for one, and a connector for the existing daughter board.

This file is the single source of truth. `build.py` turns it into the KiCad
schematic, the PCB and the fabrication files. Coordinates are in mm from the
top-left corner, x right, y down. Everything is on the top side.
"""

PROJECT = "aurora_demo_board"
TITLE = "Aurora glasses demo board"
REV = "A"

BOARD_W = 100.0
BOARD_H = 80.0
BOARD_THICKNESS = 1.6
CORNER_R = 3.0
EDGE_CLEARANCE = 0.3

R0402 = "Resistor_SMD:R_0402_1005Metric"
C0402 = "Capacitor_SMD:C_0402_1005Metric"
C0603 = "Capacitor_SMD:C_0603_1608Metric"
C0805 = "Capacitor_SMD:C_0805_2012Metric"
SOT235 = "Package_TO_SOT_SMD:SOT-23-5"
SOT236 = "Package_TO_SOT_SMD:SOT-23-6"
HDR = "Connector_PinHeader_2.54mm:PinHeader_"

TOUCH_AT = (50.0, 63.5)      # centre of the touchpad

PARTS = []
LCSC = {}


def add(ref, value, symbol, footprint, mpn, lcsc, pins, x, y, rot=0, group="", note=None, dnp=False, in_bom=True):
    d = dict(ref=ref, value=value, symbol=symbol, footprint=footprint, mpn=mpn, pins=pins,
             at=(x, y, rot, "top"), group=group, dnp=dnp, in_bom=in_bom)
    if note:
        d["note"] = note
    if lcsc:
        LCSC[ref] = lcsc
    PARTS.append(d)


# LCSC numbers, all seen in stock on 2026-12-24
CAPS = {
    "100n": (C0402, "Samsung CL05B104KO5NNNC", "C1525"),
    "1u": (C0402, "Samsung CL05A105KA5NQNC", "C52923"),
    "10u": (C0402, "Samsung CL05A106MQ5NUNC", "C15525"),
    "4.7u": (C0603, "Samsung CL10A475KO8NNNC", "C19666"),
    "22u": (C0805, "Samsung CL21A226MAQNNNE", "C45783"),
}
RES = {
    "33": ("UNI-ROYAL 0402WGF330JTCE", "C25105"),
    "470": ("UNI-ROYAL 0402WGF4700TCE", "C25117"),
    "1k": ("UNI-ROYAL 0402WGF1001TCE", "C11702"),
    "2.2k": ("UNI-ROYAL 0402WGF2201TCE", "C25879"),
    "4.7k": ("UNI-ROYAL 0402WGF4701TCE", "C25900"),
    "5.1k": ("UNI-ROYAL 0402WGF5101TCE", "C25905"),
    "10k": ("UNI-ROYAL 0402WGF1002TCE", "C25744"),
    "47k": ("UNI-ROYAL 0402WGF4702TCE", "C25792"),
}
_n = {"C": 0, "R": 0, "D": 0}


def cap(value, net, x, y, rot=0, group="", dnp=False):
    _n["C"] += 1
    fp, mpn, lc = CAPS[value]
    add(f"C{_n['C']}", value, "Device:C", fp, mpn, lc, {1: net, 2: "GND"}, x, y, rot, group, dnp=dnp)


def res(value, a, b, x, y, rot=0, group="", dnp=False):
    _n["R"] += 1
    mpn, lc = RES[value]
    add(f"R{_n['R']}", value, "Device:R", R0402, mpn, lc, {1: a, 2: b}, x, y, rot, group, dnp=dnp)


def led(rail, x, y, group, note):
    """Red LED with its resistor below it: lit whenever `rail` has power."""
    _n["D"] += 1
    k = f"LED{_n['D']}_K"
    add(f"D{_n['D']}", "red", "Device:LED", "LED_SMD:LED_0603_1608Metric", "KENTO KT-0603R", "C2286",
        {1: k, 2: rail}, x, y, 0, group, note)
    res("1k", k, "GND", x + 2.9, y, 0, group)


# =========================================================================
# USB: J1 to the laptop, a 4-port hub, J2 for a second device
# =========================================================================
G = "USB"
USBC = "Connector_USB:USB_C_Receptacle_HRO_TYPE-C-31-M-12"


def usbc(ref, vbus, dp, dn, cc1, cc2, y, note):
    add(ref, "USB-C", "Connector:USB_C_Receptacle_USB2.0_16P", USBC, "HRO TYPE-C-31-M-12", "C165948",
        {"A1": "GND", "A12": "GND", "B1": "GND", "B12": "GND", "SH": "GND",
         "A4": vbus, "A9": vbus, "B4": vbus, "B9": vbus, "A5": cc1, "B5": cc2,
         "A6": dp, "B6": dp, "A7": dn, "B7": dn}, 3.55, y, 270, G, note)


usbc("J2", "USB2_5V", "ACC_DP", "ACC_DN", "ACC_CC1", "ACC_CC2", 13.0, "Second USB port, for an accessory")
usbc("J1", "5V", "PC_DP", "PC_DN", "PC_CC1", "PC_CC2", 27.5, "To the laptop: power and data")
res("5.1k", "PC_CC1", "GND", 10.4, 24.0, 0, G)
res("5.1k", "PC_CC2", "GND", 10.4, 31.0, 0, G)
res("47k", "USB2_5V", "ACC_CC1", 10.4, 9.5, 180, G)
res("47k", "USB2_5V", "ACC_CC2", 10.4, 16.5, 180, G)


def esd(ref, vbus, dp, dn, x, y):
    add(ref, "USBLC6-2SC6", "Power_Protection:USBLC6-2SC6", SOT236, "ST USBLC6-2SC6", "C7519",
        {1: dn, 2: "GND", 3: dp, 4: dp, 5: vbus, 6: dn}, x, y, 0, G, "USB static protection")


esd("U2", "5V", "PC_DP", "PC_DN", 12.6, 27.5)
esd("U3", "USB2_5V", "ACC_DP", "ACC_DN", 12.6, 13.0)

# WCH CH334F: the port numbers are picked to keep the routing short
add("U4", "CH334F", "Interface_USB:CH334F", "Package_DFN_QFN:QFN-24-1EP_4x4mm_P0.5mm_EP2.7x2.6mm", "WCH CH334F", "C5187527",
    {3: "HUB_XO", 4: "HUB_XI", 5: "MCU_DN", 6: "MCU_DP", 11: "ACC_DN", 12: "ACC_DP",
     14: "PC_DN", 15: "PC_DP", 18: "GND", 19: "5V", 20: "HUB_3V3", 25: "GND"},
    22.0, 23.5, 180, G, "USB 2.0 hub: the laptop sees the board and the second port at once")
add("Y1", "12MHz", "Device:Crystal_GND24", "Crystal:Crystal_SMD_3225-4Pin_3.2x2.5mm", "YXC X322512MSB4SI", "C9002",
    {1: "HUB_XI", 2: "GND", 3: "HUB_XO", 4: "GND"}, 28.4, 25.4, 0, G, "The CH334F has the load capacitors inside")
cap("1u", "5V", 20.3, 28.0, 90, G)
cap("1u", "HUB_3V3", 21.9, 28.0, 90, G)
cap("100n", "HUB_3V3", 23.4, 28.0, 90, G)

add("U5", "SY6280AAC", "Aurora:SY6280AAC", SOT235, "Silergy SY6280AAC", "C55136",
    {1: "USB2_5V", 2: "GND", 3: "USB2_ISET", 4: "USB2_IN", 5: "USB2_IN"}, 16.5, 6.2, 180, G,
    "Second port's power switch, limited to 0.68 A (6800 / R)")
res("10k", "USB2_ISET", "GND", 20.0, 7.2, 0, G)
cap("1u", "USB2_IN", 20.0, 5.6, 0, G)
cap("22u", "USB2_5V", 11.5, 5.8, 90, G)

# =========================================================================
# 3.3 V for the controller and the sensors
# =========================================================================
G = "Power"
add("U6", "AMS1117-3.3", "Regulator_Linear:AMS1117-3.3", "Package_TO_SOT_SMD:SOT-223-3_TabPin2", "AMS AMS1117-3.3", "C6186",
    {1: "GND", 2: "3V3", 3: "5V"}, 11.0, 40.5, 0, G, "5 V to 3.3 V, 1 A")
cap("10u", "5V", 5.2, 43.8, 0, G)
cap("10u", "5V", 5.2, 45.2, 0, G)
cap("22u", "3V3", 17.0, 40.5, 90, G)
cap("22u", "3V3", 19.4, 40.5, 90, G)
led("3V3", 5.2, 35.2, G, "Power on")

# =========================================================================
# Controller
# =========================================================================
G = "Controller"
add("U1", "ESP32-S3-WROOM-1-N16R8", "RF_Module:ESP32-S3-WROOM-1", "RF_Module:ESP32-S3-WROOM-1",
    "Espressif ESP32-S3-WROOM-1-N16R8", "C2913202",
    {1: "GND", 40: "GND", 41: "GND", 2: "3V3", 3: "MCU_EN", 13: "MCU_DN", 14: "MCU_DP",
     27: "BTN_POWER",                                       # IO0: also "load software" when held at plug-in
     4: "PROJ_CS", 5: "PROJ_DC", 6: "PROJ_PWM",              # IO4, 5, 6
     8: "SPI_MISO", 9: "NANO_CS",                           # IO15, 16
     10: "SDA", 11: "SCL",                                  # IO17, 18
     26: "SPI_SCK", 16: "SPI_MOSI",                         # IO45, 46
     7: "T1", 12: "T2", 15: "T3", 17: "T4", 18: "T5",        # IO7, 8, 3, 9, 10
     19: "T6", 20: "T7", 21: "T8", 22: "T9",                # IO11, 12, 13, 14
     39: "CAM_D2", 38: "CAM_D1", 37: "CAM_D3", 36: "CAM_D0", 35: "CAM_D4", 34: "CAM_PCLK",
     33: "CAM_D5", 32: "CAM_D6", 31: "CAM_XCLK", 24: "CAM_D7", 25: "CAM_HREF", 23: "CAM_VSYNC"},
    45.0, 12.95, 0, G, "USB mouse, keyboard, webcam and serial; Wi-Fi and Bluetooth")
cap("22u", "3V3", 34.2, 8.2, 90, G)
cap("100n", "3V3", 32.4, 8.2, 90, G)
res("10k", "3V3", "MCU_EN", 33.6, 11.2, 0, G)
cap("1u", "MCU_EN", 33.6, 12.6, 180, G)
res("2.2k", "3V3", "SDA", 33.6, 16.0, 0, G)
res("2.2k", "3V3", "SCL", 33.6, 17.4, 0, G)
res("10k", "3V3", "BTN_POWER", 58.0, 24.8, 180, G)

add("U7", "TCA9555", "Interface_Expansion:TCA9555PWR", "Package_SO:TSSOP-24_4.4x7.8mm_P0.65mm", "TI TCA9555PWR", "C465732",
    {21: "GND", 2: "GND", 3: "GND", 22: "SCL", 23: "SDA", 24: "3V3", 12: "GND",
     4: "BTN_VOL_UP", 5: "BTN_VOL_DN", 6: "BTN_HOME", 7: "BTN_BACK", 8: "BTN_ENTER",
     9: "TOUCH_ON", 10: "CAM_3V3", 11: "IMU_3V3",
     13: "LID_3V3", 14: "PROJ_3V3", 15: "CAM_EN", 16: "NANO_EN", 17: "NANO_RST_N", 18: "NANO_IRQ",
     19: "PROJ_EN", 20: "PROJ_RST"},
    31.5, 33.5, 90, G, "Buttons, jumper sensing and on/off controls, I2C 0x20")
cap("100n", "3V3", 25.5, 36.2, 90, G)
add("U8", "TCA9546A", "Interface_Expansion:TCA9546APW", "Package_SO:TSSOP-16_4.4x5mm_P0.65mm", "TI TCA9546APWR", "C201653",
    {1: "GND", 2: "GND", 13: "GND", 3: "3V3", 14: "SCL", 15: "SDA", 16: "3V3", 8: "GND",
     4: "CAM_SDA", 5: "CAM_SCL", 6: "IMU_SDA", 7: "IMU_SCL", 9: "LID_SDA", 10: "LID_SCL",
     11: "PROJ_SDA", 12: "PROJ_SCL"},
    47.5, 34.0, 270, G, "Gives each sensor its own I2C branch, so one that is switched off can't block the rest; I2C 0x70")
cap("100n", "3V3", 42.6, 34.0, 90, G)

# =========================================================================
# Touchpad (copper on the board, read by the controller's own touch inputs)
# =========================================================================
G = "Touchpad"
add("TP1", "Touchpad", "Connector_Generic:Conn_01x09", "Aurora:Aurora_Touchpad_56x26_3Rx6C", "copper on the board", "",
    {1: "ROW1", 2: "ROW2", 3: "ROW3", 4: "COL1", 5: "COL2", 6: "COL3", 7: "COL4", 8: "COL5", 9: "COL6"},
    *TOUCH_AT, 0, G, in_bom=False)
# T1..T9 (left to right along the module's lower edge) to rows and columns
TOUCH_MAP = {1: "ROW3", 2: "ROW2", 3: "ROW1", 4: "COL1", 5: "COL2", 6: "COL3", 7: "COL4", 8: "COL5", 9: "COL6"}
for _i, _net in TOUCH_MAP.items():
    res("470", f"T{_i}", _net, 37.9 + 1.45 * (_i - 1), 28.6, 270, G)

# =========================================================================
# Buttons
# =========================================================================
G = "Buttons"
for _r, _v, _net, _x, _y in (
        ("SW1", "VOL +", "BTN_VOL_UP", 11.5, 53.5), ("SW2", "VOL -", "BTN_VOL_DN", 11.5, 62.5),
        ("SW3", "POWER", "BTN_POWER", 11.5, 71.5),
        ("SW4", "HOME", "BTN_HOME", 88.5, 53.5), ("SW5", "BACK", "BTN_BACK", 88.5, 62.5),
        ("SW6", "ENTER", "BTN_ENTER", 88.5, 71.5)):
    add(_r, _v, "Switch:SW_Push", "Button_Switch_SMD:SW_Push_1P1T_XKB_TS-1187A", "XKB TS-1187A-B-A-B", "C318884",
        {1: _net, 2: "GND"}, _x, _y, 0, G)

# =========================================================================
# On/off jumpers
# =========================================================================
G = "Jumpers"
JY = 43.6
JX = {"JP1": 26.0, "JP2": 34.2, "JP3": 42.4, "JP4": 50.6, "JP5": 58.8, "JP6": 67.0}
JUMPERS = {  # ref: (label, supply, switched side)
    "JP1": ("USB 2", "5V", "USB2_IN"), "JP2": ("CAMERA", "5V", "CAM_5V"), "JP3": ("GYRO", "3V3", "IMU_3V3"),
    "JP4": ("LIDAR", "3V3", "LID_3V3"), "JP5": ("TOUCH", "3V3", "TOUCH_ON"), "JP6": ("PROJECTOR", "5V", "PROJ_IN"),
}
for _r, (_l, _a, _b) in JUMPERS.items():
    add(_r, _l, "Connector_Generic:Conn_01x02", HDR + "1x02_P2.54mm_Vertical", "Ckmtw B-2100S02P-A110", "C124375",
        {1: _a, 2: _b}, JX[_r] - 1.27, JY, 90, G, f"Jumper on: {_l} on")
add("JP7", "NANO CHIP", "Connector_Generic:Conn_01x03", HDR + "1x03_P2.54mm_Vertical", "Ckmtw B-2100S03P-A110", "C124376",
    {1: "NDB_5V", 2: "5V", 3: "NCH_5V"}, 74.0, JY, 90, G, "1-2: daughter board on J4; 2-3: chip on U13; no jumper: off")

# =========================================================================
# Camera: OV2640, 24-pin
# =========================================================================
G = "Camera"
add("J3", "Camera", "Connector_Generic_MountingPin:Conn_01x24_MountingPin",
    "Aurora:Jushuo_AFC01-S24FCA-00_1x24-1MP_P0.50_Horizontal", "JUSHUO AFC01-S24FCA-00", "C262669",
    {2: "GND", 3: "CAM_SDA", 4: "CAM_2V8", 5: "CAM_SCL", 6: "CAM_RST", 7: "CAM_VSYNC", 8: "GND", 9: "CAM_HREF",
     10: "CAM_1V2", 11: "CAM_3V3", 12: "CAM_D7", 13: "CAM_XCLK", 14: "CAM_D6", 15: "GND", 16: "CAM_D5",
     17: "CAM_PCLK", 18: "CAM_D4", 19: "CAM_D0", 20: "CAM_D3", 21: "CAM_D1", 22: "CAM_D2", "MP": "GND"},
    78.0, 6.6, 180, G, "OV2640 module, 24-pin 0.5 mm, contacts down")


def ldo(ref, volts, vin, en, vout, x, y, rot, group, note, dnp=False):
    sym, mpn, lc = {"3.3": ("Regulator_Linear:AP2112K-3.3", "Diodes AP2112K-3.3TRG1", "C51118"),
                    "1.2": ("Regulator_Linear:AP2112K-1.2", "Diodes AP2112K-1.2TRG1", "C460310"),
                    "2.8": ("Regulator_Linear:ME6211C28M5", "MICRONE ME6211C28M5G-N", "C53099")}[volts]
    add(ref, sym.split(":")[1], sym, SOT235, mpn, lc, {1: vin, 2: "GND", 3: en, 5: vout}, x, y, rot, group, note, dnp=dnp)


ldo("U9", "3.3", "CAM_5V", "CAM_EN", "CAM_3V3", 90.0, 12.0, 0, G, "Camera supply, switched by software and by JP2")
ldo("U10", "2.8", "CAM_3V3", "CAM_3V3", "CAM_2V8", 90.0, 6.6, 0, G, "Camera analogue supply")
ldo("U11", "1.2", "CAM_3V3", "CAM_3V3", "CAM_1V2", 82.0, 14.0, 0, G, "Camera core supply (OV2640)")
cap("1u", "CAM_5V", 86.3, 10.6, 90, G)
cap("10u", "CAM_3V3", 93.8, 11.2, 90, G)
cap("1u", "CAM_2V8", 92.6, 8.0, 90, G)
cap("1u", "CAM_1V2", 85.0, 13.6, 90, G)
cap("100n", "CAM_3V3", 78.6, 13.4, 90, G)
res("10k", "CAM_EN", "GND", 90.0, 14.8, 0, G)
res("10k", "CAM_3V3", "GND", 90.0, 16.2, 0, G)
res("10k", "CAM_3V3", "CAM_RST", 82.0, 10.6, 180, G)
cap("100n", "CAM_RST", 82.0, 9.2, 0, G)
res("4.7k", "CAM_3V3", "CAM_SDA", 82.0, 17.0, 0, G)
res("4.7k", "CAM_3V3", "CAM_SCL", 82.0, 18.4, 0, G)
led("CAM_3V3", 64.5, 9.0, G, "Camera on: wired to the camera's own supply, so software can't hide it")

# =========================================================================
# Gyro and lidar
# =========================================================================
G = "Gyro"
add("U12", "LSM6DSV16X", "Sensor_Motion:LSM6DSL", "Package_LGA:LGA-14_3x2.5mm_P0.5mm_LayoutBorder3x4y",
    "ST LSM6DSV16XTR", "C5267406",
    {1: "GND", 2: "GND", 3: "GND", 5: "IMU_3V3", 6: "GND", 7: "GND", 8: "IMU_3V3", 12: "IMU_3V3",
     13: "IMU_SCL", 14: "IMU_SDA"}, 57.5, 34.0, 0, G, "Gyro and accelerometer, I2C 0x6A; same pins as the LSM6DSL symbol")
cap("100n", "IMU_3V3", 60.4, 34.0, 90, G)
cap("100n", "IMU_3V3", 57.5, 36.6, 0, G)
res("4.7k", "IMU_3V3", "IMU_SDA", 54.4, 33.0, 90, G)
res("4.7k", "IMU_3V3", "IMU_SCL", 53.2, 33.0, 90, G)
res("10k", "IMU_3V3", "GND", 57.5, 31.4, 0, G)
led("IMU_3V3", JX["JP3"] - 1.5, 47.4, G, "Gyro on")

G = "Lidar"
add("U14", "VL53L5CX", "Aurora:VL53L5CX", "Aurora:ST_VL53L5CX", "ST VL53L5CXV0GC/1", "C3178303",
    {"A4": "LID_3V3", "B1": "LID_3V3", "B7": "LID_3V3", "C3": "LID_SDA", "C4": "LID_SCL", "A3": "LID_INT",
     "A5": "LID_LPN", "A1": "LID_RST", "C2": "LID_IO", "A2": "GND", "A6": "GND", "A7": "GND", "C6": "GND",
     "C1": "GND", "C7": "GND", "B4": "GND"}, 68.0, 32.5, 0, G, "8 x 8 zone laser distance sensor, I2C 0x29, looks up")
cap("4.7u", "LID_3V3", 63.0, 32.5, 90, G)
cap("100n", "LID_3V3", 72.6, 32.5, 90, G)
res("47k", "LID_3V3", "LID_INT", 69.9, 35.6, 90, G)
res("47k", "LID_3V3", "LID_LPN", 67.2, 35.6, 90, G)
res("47k", "LID_RST", "GND", 71.2, 35.6, 90, G)
res("47k", "LID_3V3", "LID_IO", 69.8, 29.4, 90, G)
res("4.7k", "LID_3V3", "LID_SDA", 68.5, 29.4, 90, G)
res("4.7k", "LID_3V3", "LID_SCL", 67.2, 29.4, 90, G)
res("10k", "LID_3V3", "GND", 65.0, 35.6, 90, G)
led("LID_3V3", JX["JP4"] - 1.5, 47.4, G, "Lidar on")

G = "Touchpad"
res("10k", "TOUCH_ON", "GND", 58.8, 40.0, 0, G)
led("TOUCH_ON", JX["JP5"] - 1.5, 47.4, G, "Touchpad on")

# =========================================================================
# Projector / display connector
# =========================================================================
G = "Projector"
add("J5", "PROJECTOR", "Connector_Generic:Conn_02x06_Odd_Even", HDR + "2x06_P2.54mm_Vertical", "XFCN PZ254V-12-12P", "C492423",
    {1: "PROJ_5V", 2: "GND", 3: "PROJ_3V3", 4: "GND", 5: "SPI_SCK", 6: "SPI_MOSI", 7: "PROJ_CS", 8: "PROJ_DC",
     9: "PROJ_RST", 10: "PROJ_PWM", 11: "PROJ_SDA", 12: "PROJ_SCL"}, 94.0, 35.4, 0, G,
    "Power, brightness and small-display data for the projector")
add("U15", "SY6280AAC", "Aurora:SY6280AAC", SOT235, "Silergy SY6280AAC", "C55136",
    {1: "PROJ_5V", 2: "GND", 3: "PROJ_ISET", 4: "PROJ_EN", 5: "PROJ_IN"}, 86.0, 44.0, 0, G,
    "Projector power switch, limited to 0.68 A")
res("10k", "PROJ_ISET", "GND", 83.0, 46.6, 0, G)
res("10k", "PROJ_EN", "GND", 86.4, 46.6, 0, G)
cap("1u", "PROJ_IN", 89.4, 46.2, 90, G)
cap("22u", "PROJ_5V", 90.0, 42.6, 90, G)
ldo("U16", "3.3", "PROJ_5V", "PROJ_5V", "PROJ_3V3", 89.0, 38.0, 0, G, "3.3 V for small displays")
cap("1u", "PROJ_3V3", 86.4, 35.2, 0, G)
res("10k", "PROJ_3V3", "GND", 89.2, 35.2, 0, G)
res("4.7k", "PROJ_3V3", "PROJ_SDA", 97.8, 51.2, 90, G)
res("4.7k", "PROJ_3V3", "PROJ_SCL", 96.4, 51.2, 90, G)
led("PROJ_3V3", JX["JP6"] - 1.5, 47.4, G, "Projector on")

# =========================================================================
# Aurora-Nano-U: a place for the bare chip, and the daughter board's connector
# =========================================================================
G = "Nano chip"
# With an ordinary same-side 12-pin FFC, pin n here meets pin 13 - n on the
# daughter board, so this list is the daughter board's J1 read backwards.
add("J4", "NANO BOARD", "Connector_Generic_MountingPin:Conn_01x12_MountingPin",
    "Connector_FFC-FPC:Hirose_FH12-12S-0.5SH_1x12-1MP_P0.50mm_Horizontal", "Hirose FH12-12S-0.5SH(55)", "C88360",
    {1: "GND", 2: "NANO_EN", 3: "NANO_RST_N", 4: "NANO_IRQ", 5: "SPI_MOSI", 6: "SPI_MISO", 8: "NANO_CS",
     9: "3V3", 10: "SPI_SCK", 11: "GND", 12: "NDB_5V", "MP": "GND"}, 95.4, 25.5, 90, G,
    "Aurora-Nano-U daughter board, 12-pin 0.5 mm same-side FFC")
add("U13", "Aurora-Nano-U", "Aurora:Aurora-Nano-U_QFN24", "Package_DFN_QFN:QFN-24-1EP_4x4mm_P0.5mm_EP2.6x2.6mm",
    "Aurora-Nano-U (IHP SG13G2, QFN-24)", "",
    {3: "GND", 4: "N_3V3", 5: "NANO_IRQ", 8: "N_CLK", 9: "N_1V2", 10: "GND", 11: "NANO_RST_N", 14: "SPI_MOSI",
     15: "N_3V3", 16: "GND", 17: "N_MISO", 20: "NANO_CS", 21: "GND", 22: "N_1V2", 23: "SPI_SCK", 25: "GND"},
    81.0, 28.5, 0, G, "Fitted by hand when the chip arrives", dnp=True)
ldo("U17", "3.3", "NCH_5V", "NANO_EN", "N_3V3", 77.4, 38.6, 0, G, "Chip I/O supply")
ldo("U18", "1.2", "N_3V3", "N_3V3", "N_1V2", 82.8, 38.6, 0, G, "Chip core supply")
cap("1u", "NCH_5V", 74.8, 38.6, 90, G)
cap("1u", "N_3V3", 80.1, 38.6, 90, G)
cap("1u", "N_1V2", 82.4, 35.8, 0, G)
cap("100n", "N_3V3", 77.4, 28.2, 90, G)
cap("100n", "N_3V3", 84.6, 28.6, 90, G)
cap("100n", "N_1V2", 81.0, 32.0, 0, G)
cap("100n", "N_1V2", 81.0, 25.0, 180, G)
add("Y2", "40MHz", "Oscillator:SiT8008xx-2x-xxE", "Oscillator:Oscillator_SMD_SiT_PQFN-4Pin_2.5x2.0mm",
    "Seiko Epson X1G0041710150 (SG-210STF 40 MHz)", "C256001", {1: "N_3V3", 2: "GND", 3: "N_OSC", 4: "N_3V3"},
    76.8, 34.4, 0, G, "Chip clock, fitted with the chip", dnp=True)
cap("100n", "N_3V3", 74.4, 34.4, 90, G, dnp=True)
res("33", "N_OSC", "N_CLK", 78.4, 31.8, 90, G)
res("33", "N_MISO", "SPI_MISO", 85.8, 26.4, 0, G)
res("10k", "NANO_EN", "GND", 88.6, 20.0, 0, G)
res("10k", "NANO_RST_N", "GND", 88.6, 21.4, 0, G)
res("10k", "NANO_IRQ", "GND", 88.6, 22.8, 0, G)

# Mounting holes, M3
HOLES = [(3.7, 3.7), (96.3, 3.7), (3.7, 76.3), (96.3, 76.3)]

POWER_NETS = ["GND", "5V", "CAM_5V", "USB2_IN", "PROJ_IN", "NCH_5V", "IMU_3V3", "LID_3V3"]

_rails = sorted({n for p in PARTS for n in p["pins"].values()
                 if n in ("5V", "3V3") or n.endswith(("_5V", "_3V3", "_IN", "_2V8", "_1V2"))})
_main = ["5V", "USB2_IN", "USB2_5V", "PROJ_IN", "PROJ_5V"]   # up to 1.9 A from the laptop
NET_CLASSES = {
    "Main5V": dict(nets=_main, track=0.6, clearance=0.15),
    "Power": dict(nets=[n for n in _rails if n not in _main], track=0.3, clearance=0.15),
    "USB": dict(nets=["PC_DP", "PC_DN", "ACC_DP", "ACC_DN", "MCU_DP", "MCU_DN"], track=0.2, clearance=0.15),
}

# Silkscreen text: (text, x, y, size, justify)
SILK = [
    ("LAPTOP", 12.2, 33.1, 1.1, "C"), ("USB 2", 12.6, 18.9, 1.1, "C"),
    ("CAMERA", 74.0, 9.2, 1.1, "C"), ("AURORA NANO-U CHIP", 80.0, 22.8, 0.8, "C"),
    ("NANO BOARD", 95.0, 18.4, 0.8, "C"),
    ("LIDAR", 68.0, 38.4, 1.0, "C"), ("GYRO", 57.5, 29.9, 0.8, "C"),
    ("JUMPER ON = PART ON", 30.6, 39.6, 0.8, "C"),
    ("TOUCHPAD", 50.0, 78.3, 1.1, "C"),
    ("AURORA GLASSES DEMO BOARD  REV A", 21.3, 2.2, 0.9, "C"),
    ("PROJECTOR", 95.3, 33.1, 0.8, "C"),
] + [(p["value"], p["at"][0], p["at"][1] + 4.3, 1.2, "C") for p in PARTS if p["ref"].startswith("SW")] \
  + [(l, JX[r], JY - 2.3, 0.9, "C") for r, (l, _a, _b) in JUMPERS.items()] \
  + [("NANO", 76.54, JY - 2.3, 0.9, "C"), ("BOARD", 73.6, JY + 2.3, 0.8, "C"), ("CHIP", 79.6, JY + 2.3, 0.8, "C")]
