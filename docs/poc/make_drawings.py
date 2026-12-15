"""Draw the self-contained POC's system diagram and connector map as SVG.

Everything sits in the frame: the Qualcomm QCS6490 SoM (Lantronix Open-Q 6490CS) on our new Aurora compute
carrier in the left arm, wired to our own boards by FPC:
  - I/O carrier (hardware/io-carrier), 24-pin J1: same pin map on both ends, 1.8 V logic as the carrier was drawn
  - Aurora-Nano-U daughter board (hardware/nano-u-daughter), 12-pin J1, SPI at 1.8 V VIO
  - temple touchpad (hardware/temple-touchpad), plugged into the I/O carrier's J2 through an adapter lead
SoM pin numbers come from Lantronix's hardware documentation (Tech Portal); the map names the SoM function.
Run: python3 docs/poc/make_drawings.py
"""
import os

OUT = os.path.join(os.path.dirname(__file__), "img")
INK, QUIET, EDGE, ACC = "#1b1f24", "#5b6470", "#7a828e", "#1f6feb"
PWR, GNDC, SIG, HS = "#c0392b", "#2d3436", "#1f6feb", "#8e44ad"
FONT = "font-family='Helvetica,Arial,sans-serif'"


def esc(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def text(x, y, s, size=13, anchor="start", weight=400, fill=INK):
    return f"<text x='{x}' y='{y}' font-size='{size}' text-anchor='{anchor}' font-weight='{weight}' fill='{fill}' {FONT}>{esc(s)}</text>"


def rect(x, y, w, h, stroke=EDGE, fill="none", sw=1.25, rx=8):
    return f"<rect x='{x}' y='{y}' width='{w}' height='{h}' rx='{rx}' fill='{fill}' stroke='{stroke}' stroke-width='{sw}'/>"


def line(x1, y1, x2, y2, c=SIG, sw=2, dash=None):
    d = f" stroke-dasharray='{dash}'" if dash else ""
    return f"<line x1='{x1}' y1='{y1}' x2='{x2}' y2='{y2}' stroke='{c}' stroke-width='{sw}'{d}/>"


def dot(x, y, c):
    return f"<circle cx='{x}' cy='{y}' r='3.5' fill='{c}'/>"


# (SoM side / compute carrier, net, far-end pin, colour)
IO = [
    ("GND", "GND", "1, 4, 7, 24  GND", GNDC),
    ("charger input (BQ25620 VBUS)", "VBUS", "2, 3  VBUS  (magnetic pogo pads)", PWR),
    ("SoM USB 2.0 D+ / D-", "USB", "5, 6  USB_DP / USB_DN  (pogo pads)", HS),
    ("battery (VBAT, 3.8 V)", "VBAT", "8  VBAT  (privacy LED supply)", PWR),
    ("1.8 V rail (SoM VREG_L 1.8 V / LDO)", "1.8 V", "9  +1V8", PWR),
    ("camera 2.8 V LDO output", "2V8", "10  CAM_2V8_IN", PWR),
    ("camera AVDD 2.8 V input (back to J3)", "2V8 SW", "11  CAM_2V8_SW", PWR),
    ("SoM GPIO, camera power enable", "EN", "12  CAM_PWR_EN", SIG),
    ("SoM I2C (QUP), shared with IMU", "SDA/SCL", "13, 14  TP_SDA / TP_SCL", SIG),
    ("SoM GPIO, wake-capable IRQ", "RDY", "15  TP_RDY", SIG),
    ("SoM GPIO", "RST", "16  TP_RST", SIG),
    ("SoM PMIC power key (KPDPWR_N)", "PWR", "17  PWR_KEY", SIG),
    ("SoM GPIO x3", "keys", "18-20  CAM_KEY, VOL_UP, VOL_DN", SIG),
    ("SoM GPIO, wake-capable", "HALL", "21  HALL_INT", SIG),
    ("PMIC ADC (or carrier ADC)", "NTC", "22, 23  NTC_SKIN / NTC_BATT", SIG),
]
NANO = [
    ("battery (VBAT, 3.8 V)", "VBAT", "1  VBAT", PWR),
    ("GND", "GND", "2, 12  GND", GNDC),
    ("1.8 V rail", "1.8 V", "4  VIO", PWR),
    ("SoM SPI (QUP), own bus", "SPI", "3, 5, 7, 8  SCK, CS_N, MISO, MOSI", SIG),
    ("SoM GPIO x2 (IRQ wake-capable)", "IRQ/BUSY", "9, 6  NANO_IRQ, NANO_BUSY", SIG),
    ("SoM GPIO x2", "RST/EN", "10, 11  NANO_RST_N, NANO_EN", SIG),
]


def hookup():
    W, RH = 1600, 30
    cx0, cx1 = 40, 520        # compute carrier column
    fx0, fx1 = 860, 1240      # far-end boards
    y0 = 200
    yn = y0 + len(IO) * RH + 130
    H = yn + len(NANO) * RH + 120
    o = [f"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 {W} {H}' width='{W}' height='{H}'>", f"<rect width='{W}' height='{H}' fill='white'/>",
         text(40, 46, "Connector map: our boards on the Aurora compute carrier", 24, weight=600),
         text(40, 74, "Each row is one wire or pin group in an FPC. Red = power, black = ground, blue = 1.8 V signal, purple = high speed. All logic is 1.8 V, as our boards were drawn.", 15, fill=QUIET)]
    o.append(rect(cx0, y0 - 80, cx1 - cx0, H - y0 - 20, stroke=INK, sw=3))
    o.append(text(cx0 + 16, y0 - 52, "Aurora compute carrier (our new PCB, left arm)", 16, weight=600))
    o.append(text(cx0 + 16, y0 - 32, "Qualcomm QCS6490 SoM; SoM pin numbers from Lantronix's hardware guide", 12.5, fill=QUIET))

    def group(rows, yy, conn, title, sub):
        o.append(text(cx1 - 14, yy - 14, conn, 13, "end", 600))
        o.append(rect(fx0, yy - 50, fx1 - fx0, len(rows) * RH + 64, stroke=INK, sw=3))
        o.append(text(fx0 + 14, yy - 28, title, 16, weight=600))
        o.append(text(fx0 + 14, yy - 10, sub, 12.5, fill=QUIET))
        for i, (a, net, b, c) in enumerate(rows):
            y = yy + i * RH + RH / 2 + 4
            o.append(text(cx1 - 14, y + 4.5, a, 12.5, "end"))
            o.append(line(cx1, y, fx0, y, c, 2)); o.append(dot(cx1, y, c)); o.append(dot(fx0, y, c))
            o.append(text((cx1 + fx0) / 2, y - 5, net, 11.5, "middle", fill=c if c != GNDC else INK))
            o.append(text(fx0 + 12, y + 4.5, b, 12.5))
    group(IO, y0, "J1  24-pin 0.5 mm FPC (Hirose FH12-24S)", "I/O carrier, J1", "our PCB, right arm; same pin map on both ends")
    group(NANO, yn, "J2  12-pin 0.5 mm FPC (Hirose FH12-12S)", "Aurora-Nano-U board, J1", "our PCB + our IHP__TPU4572 chip, right arm")
    # touchpad adapter + other connectors on the right
    tx0, tx1 = 1290, 1580
    TOUCH = [("1  +1V8", "2  VDD", PWR), ("2  TP_SDA", "3  SDA", SIG), ("3  TP_SCL", "4  SCL", SIG), ("4  TP_RDY", "5  RDY/MCLR", SIG),
             ("5  TP_RST", "not connected", QUIET), ("6  GND", "1, 6  GND", GNDC)]
    ty = y0 + 20
    o.append(rect(tx0, ty - 60, tx1 - tx0, len(TOUCH) * RH + 76, stroke=INK, sw=3))
    o.append(text(tx0 + 14, ty - 38, "Temple touchpad (our flex)", 16, weight=600))
    o.append(text(tx0 + 14, ty - 20, "I/O carrier J2 (6-pin FPC) to touchpad", 12.5, fill=QUIET))
    o.append(text(tx0 + 14, ty - 4, "J1 (6-pin JST SH): hand-made lead", 12.5, fill=QUIET))
    for i, (a, b, c) in enumerate(TOUCH):
        y = ty + 10 + i * RH + RH / 2
        o.append(text(tx0 + 14, y + 4.5, "J2." + a, 12)); o.append(line(tx0 + 112, y, tx0 + 134, y, c, 2)); o.append(text(tx0 + 140, y + 4.5, b, 12))
    o.append(line(fx1, ty + 60, tx0, ty + 60, INK, 1.5, "6 4"))
    oy = ty + len(TOUCH) * RH + 50
    o.append(rect(tx0, oy, tx1 - tx0, 330, stroke=INK, sw=1.5))
    o.append(text(tx0 + 14, oy + 24, "Other carrier connectors", 16, weight=600))
    for k, (a, b) in enumerate([("J3  camera, 4-lane CSI", "IMX577 module (from the dev kit)"), ("J4  HDMI out (LT9611UXC)", "thin HDMI FPC to the display board"),
                                ("J5  battery", "3.8 V cells in parallel, each protected"), ("J6  USB-C", "flashing, adb, bench power"),
                                ("J7  5 V out (TPS61023)", "display HDMI board power")]):
        o.append(text(tx0 + 14, oy + 54 + 52 * k, a, 13, weight=600)); o.append(text(tx0 + 14, oy + 72 + 52 * k, b, 12.5, fill=QUIET))
    o.append(text(40, H - 24, "Choose same-side or opposite-side FPC cables so pin 1 meets pin 1. The I/O carrier's pin map was drawn for a Qualcomm board, so it is used unchanged.", 13, fill=QUIET))
    o.append("</svg>")
    return "\n".join(o)


def system():
    W, H = 1600, 800
    o = [f"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 {W} {H}' width='{W}' height='{H}'>", f"<rect width='{W}' height='{H}' fill='white'/>",
         "<defs><marker id='a' viewBox='0 0 10 10' refX='9' refY='5' markerWidth='7' markerHeight='7' orient='auto-start-reverse'><path d='M0 0L10 5L0 10z' fill='#5b6470'/></marker></defs>",
         text(40, 46, "Everything is inside the glasses: no phone, no belt pack", 24, weight=600),
         text(40, 74, "Bold boxes are our own designs. The left arm holds the computer and battery, the right arm the controls, our chip and the display driver.", 15, fill=QUIET)]

    def box(x, y, w, h, title, lines, ours=False, accent=False):
        o.append(rect(x, y, w, h, stroke=ACC if accent else INK, sw=3 if ours else 1.3, fill="#eaf2fe" if accent else "white"))
        o.append(text(x + w / 2, y + 26, title, 16, "middle", 600))
        for k, s in enumerate(lines):
            o.append(text(x + w / 2, y + 48 + 18 * k, s, 13, "middle", fill=QUIET))

    def arrow(d, label=None, lx=0, ly=0, c="#5b6470"):
        o.append(f"<path d='{d}' fill='none' stroke='{c}' stroke-width='2' marker-end='url(#a)'/>")
        if label:
            o.append(text(lx, ly, label, 12.5, "middle"))

    def zone(x, y, w, h, name):
        o.append(rect(x, y, w, h, stroke=EDGE, fill="#f4f6f8"))
        o.append(text(x + 18, y + 28, name, 17, weight=600))
    zone(30, 100, 520, 680, "Left arm")
    zone(570, 100, 460, 680, "Front")
    zone(1050, 100, 520, 680, "Right arm")
    box(60, 170, 460, 170, "Aurora compute carrier (our new PCB)", ["Qualcomm QCS6490 SoM: 8 cores, Adreno 643,", "12.5 TOPS AI, 8 GB, Android 13", "Wi-Fi 6 + BT module, IMU, mics, speaker amp,", "DSI-to-HDMI bridge, charger + fuel gauge"], ours=True, accent=True)
    box(60, 410, 220, 110, "Battery", ["1 cell in the arm +", "2 in the ear pieces,", "3.8 V, about 4 Wh"])
    box(300, 410, 220, 110, "Speaker + 2 mics", ["on the carrier;", "Bluetooth earbuds", "also work"])
    box(60, 580, 460, 90, "USB-C (in the cable slot)", ["flashing, adb, bench power"])
    box(600, 170, 400, 90, "Waveguide display", ["right eye, full colour 800 x 480"], accent=True)
    box(600, 320, 400, 100, "IMX577 12 MP camera", ["right corner, 4-lane CSI flex"])
    box(600, 470, 400, 90, "Left eye", ["plain clear lens"])
    box(600, 610, 400, 110, "FPC channel over the optics", ["24-pin, 12-pin, HDMI and camera", "flexes cross here"])
    box(1080, 170, 460, 90, "Display HDMI/AV board", ["comes with the waveguide module"])
    box(1080, 310, 460, 110, "I/O carrier (our PCB)", ["4 buttons, fold sensor, privacy LED,", "thermistors, magnetic charging pads"], ours=True)
    box(1080, 470, 220, 110, "Temple touchpad", ["our flex, IQS7211E,", "on I/O carrier J2"], ours=True)
    box(1320, 470, 220, 110, "Aurora-Nano-U", ["our PCB + our chip,", "SPI, AI helper"], ours=True)
    box(1080, 630, 460, 90, "501045 cell, ear piece", ["wired back to the left arm"])
    arrow("M520 200 H540 V140 H1310 V170", "HDMI from the carrier's DSI-to-HDMI bridge", 800, 133)
    arrow("M1080 215 H1000", "flex", 1040, 207)
    arrow("M520 260 H560 V370 H600", "CSI", 578, 316)
    arrow("M520 290 H1040 V365 H1080", "24-pin FPC", 800, 284)
    arrow("M520 305 H1060 V600 H1430 V580", "12-pin FPC (SPI)", 1250, 594)
    arrow("M1190 420 V470", "J2", 1206, 450)
    arrow("M170 410 V340", "3.8 V", 195, 380)
    arrow("M410 410 V340", None)
    arrow("M290 580 V340", None)
    arrow("M1310 720 V750 H45 V465 H60", "battery leads", 740, 743)
    o.append("</svg>")
    return "\n".join(o)


os.makedirs(OUT, exist_ok=True)
for name, fn in (("hookup", hookup), ("system", system)):
    with open(os.path.join(OUT, name + ".svg"), "w") as f:
        f.write(fn())
    print("wrote", name)
