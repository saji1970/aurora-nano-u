"""Draw the POC hookup (pin by pin) and the system block diagram as SVG.

The hookup connects our own boards to a Raspberry Pi Pico that sits in the clip-on pod:
  - I/O carrier (hardware/io-carrier), 24-pin J1, pin map from its design.py
  - Aurora-Nano-U daughter board (hardware/nano-u-daughter), 12-pin J1
  - temple touchpad (hardware/temple-touchpad), plugged into the carrier's J2 through an adapter lead
  - Adafruit BNO085 head-motion sensor
Every row is one wire, drawn straight across. Run: python3 docs/poc/make_drawings.py
"""
import os

OUT = os.path.join(os.path.dirname(__file__), "img")
INK, QUIET, EDGE, ACC = "#1b1f24", "#5b6470", "#7a828e", "#1f6feb"
PWR, GNDC, SIG = "#c0392b", "#2d3436", "#1f6feb"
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


# (Pico pin, net, carrier/nano pin, colour, note)
CARRIER = [
    ("VBUS  pin 40", "5 V", "8   VBAT  (privacy LED supply)", PWR, ""),
    ("3V3(OUT)  pin 36", "3.3 V", "9   +1V8  (runs at 3.3 V in the POC)", PWR, ""),
    ("VBUS  pin 40", "5 V", "10  CAM_2V8_IN  (camera power in)", PWR, ""),
    ("GP15  pin 20", "CAM_PWR_EN", "12  CAM_PWR_EN", SIG, ""),
    ("GP4  pin 6  (I2C0 SDA)", "SDA", "13  TP_SDA", SIG, ""),
    ("GP5  pin 7  (I2C0 SCL)", "SCL", "14  TP_SCL", SIG, ""),
    ("GP6  pin 9", "RDY", "15  TP_RDY", SIG, ""),
    ("GP10  pin 14  (pull-up on)", "PWR_KEY", "17  PWR_KEY", SIG, ""),
    ("GP11  pin 15", "CAM_KEY", "18  CAM_KEY", SIG, ""),
    ("GP12  pin 16", "VOL_UP", "19  VOL_UP", SIG, ""),
    ("GP13  pin 17", "VOL_DN", "20  VOL_DN", SIG, ""),
    ("GP14  pin 19", "HALL", "21  HALL_INT", SIG, ""),
    ("GP26  pin 31  (ADC0)", "NTC_SKIN", "22  NTC_SKIN", SIG, "10 k to 3.3 V"),
    ("GP27  pin 32  (ADC1)", "NTC_BATT", "23  NTC_BATT", SIG, "10 k to 3.3 V"),
    ("GND  pin 38", "GND", "1, 4, 7, 24  GND", GNDC, ""),
]
NANO = [
    ("VBUS  pin 40", "5 V", "1   VBAT", PWR, ""),
    ("3V3(OUT)  pin 36", "3.3 V", "4   VIO", PWR, ""),
    ("GP18  pin 24  (SPI0 SCK)", "SCK", "3   SPI_SCK", SIG, ""),
    ("GP19  pin 25  (SPI0 TX)", "MOSI", "8   SPI_MOSI", SIG, ""),
    ("GP16  pin 21  (SPI0 RX)", "MISO", "7   SPI_MISO", SIG, ""),
    ("GP17  pin 22", "CS", "5   SPI_CS_N", SIG, ""),
    ("GP20  pin 26", "IRQ", "9   NANO_IRQ", SIG, ""),
    ("GP21  pin 27", "BUSY", "6   NANO_BUSY", SIG, ""),
    ("GP22  pin 29", "RST", "10  NANO_RST_N", SIG, ""),
    ("GP8  pin 11", "EN", "11  NANO_EN", SIG, ""),
    ("GND  pin 23", "GND", "2, 12  GND", GNDC, ""),
]
TOUCH = [("1  +1V8 (3.3 V)", "2  VDD", PWR), ("2  TP_SDA", "3  SDA", SIG), ("3  TP_SCL", "4  SCL", SIG),
         ("4  TP_RDY", "5  RDY/MCLR", SIG), ("5  TP_RST", "not connected", QUIET), ("6  GND", "1 and 6  GND", GNDC)]


def hookup():
    W, RH = 1600, 30
    px0, px1 = 360, 640          # Pico box
    cx0, cx1 = 900, 1260         # carrier / nano boxes
    y0c = 190
    y0n = y0c + len(CARRIER) * RH + 120
    H = y0n + len(NANO) * RH + 150
    o = [f"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 {W} {H}' width='{W}' height='{H}'>",
         f"<rect width='{W}' height='{H}' fill='white'/>",
         text(40, 46, "POC hookup: our boards wired to the Pico in the clip-on pod", 24, weight=600),
         text(40, 74, "Each row is one wire. Red = power, black = ground, blue = signal. Pin numbers are the physical pins on each connector.", 15, fill=QUIET)]
    # Pico box spans both groups
    o.append(rect(px0, y0c - 70, px1 - px0, H - (y0c - 70) - 60, stroke=INK, sw=1.5))
    o.append(text((px0 + px1) / 2, y0c - 42, "Raspberry Pi Pico", 17, "middle", 600))
    o.append(text((px0 + px1) / 2, y0c - 22, "in the clip-on pod, USB to the hub", 12.5, "middle", fill=QUIET))

    def group(rows, y0, title, sub, x0, x1):
        top = y0 - 50
        o.append(rect(x0, top, x1 - x0, len(rows) * RH + 64, stroke=INK, sw=1.5))
        o.append(text(x0 + 14, top + 22, title, 16, weight=600))
        o.append(text(x0 + 14, top + 40, sub, 12.5, fill=QUIET))
        for i, (pp, net, tp, c, note) in enumerate(rows):
            y = y0 + i * RH + RH / 2
            o.append(text(px1 - 10, y + 4.5, pp, 12.5, "end"))
            o.append(line(px1, y, x0, y, c, 2))
            o.append(dot(px1, y, c)); o.append(dot(x0, y, c))
            o.append(text((px1 + x0) / 2, y - 5, net, 11.5, "middle", fill=c if c != GNDC else INK))
            o.append(text(x0 + 10, y + 4.5, tp, 12.5))
            if note:
                o.append(text(x0 - 8, y + 16, note, 10.5, "end", fill=QUIET))
    group(CARRIER, y0c, "I/O carrier, J1 (24-pin 0.5 mm FPC)", "our PCB (hardware/io-carrier)", cx0, cx1)
    group(NANO, y0n, "Aurora-Nano-U board, J1 (12-pin 0.5 mm FPC)", "our PCB + our IHP__TPU4572 chip", cx0, cx1)
    o.append(text(cx0 + 14, y0c + len(CARRIER) * RH + 30, "Not used in the POC: J1 2-3 VBUS, 5-6 USB D+/D-", 11.5, fill=QUIET))
    o.append(text(cx0 + 14, y0c + len(CARRIER) * RH + 46, "(magnetic charging pads) and 16 TP_RST.", 11.5, fill=QUIET))
    # BNO085 on the left, tapping 3.3 V, SDA, SCL, GND
    bx0, bx1 = 60, 250
    rows = {1: "VIN", 4: "SDA", 5: "SCL", 14: "GND"}
    o.append(rect(bx0, y0c - 50, bx1 - bx0, 15 * RH + 64, stroke=INK, sw=1.5))
    o.append(text(bx0 + 14, y0c - 28, "BNO085 motion", 16, weight=600))
    o.append(text(bx0 + 14, y0c - 10, "Adafruit breakout, I2C 0x4A", 12.5, fill=QUIET))
    for i, n in rows.items():
        y = y0c + i * RH + RH / 2
        c = PWR if n == "VIN" else GNDC if n == "GND" else SIG
        o.append(text(bx1 - 10, y + 4.5, n, 12.5, "end"))
        o.append(line(bx1, y, px0, y, c, 2)); o.append(dot(bx1, y, c)); o.append(dot(px0, y, c))
        o.append(text(px0 + 10, y + 4.5, {"VIN": "3V3(OUT)  pin 36", "SDA": "GP4  pin 6", "SCL": "GP5  pin 7", "GND": "GND  pin 38"}[n], 12.5))
    o.append(text(bx0 + 14, y0c + 8 * RH, "Same I2C bus as", 12.5, fill=QUIET))
    o.append(text(bx0 + 14, y0c + 8 * RH + 18, "the touchpad (0x56)", 12.5, fill=QUIET))
    # touchpad adapter lead, right of the carrier
    tx0, tx1 = 1310, 1580
    ty = y0c + 4 * RH
    o.append(rect(tx0, ty - 60, tx1 - tx0, len(TOUCH) * RH + 76, stroke=INK, sw=1.5))
    o.append(text(tx0 + 14, ty - 38, "Temple touchpad (our flex)", 16, weight=600))
    o.append(text(tx0 + 14, ty - 20, "carrier J2 (6-pin FPC) to touchpad J1", 12.5, fill=QUIET))
    o.append(text(tx0 + 14, ty - 4, "(6-pin JST SH): hand-made adapter lead", 12.5, fill=QUIET))
    for i, (a, b, c) in enumerate(TOUCH):
        y = ty + 10 + i * RH + RH / 2
        o.append(text(tx0 + 14, y + 4.5, "J2." + a, 12))
        o.append(line(tx0 + 128, y, tx0 + 150, y, c, 2))
        o.append(text(tx0 + 156, y + 4.5, b, 12))
    o.append(line(cx1, ty + 60, tx0, ty + 60, INK, 1.5, "6 4"))
    # camera power through the carrier's privacy switch
    cy = y0c + 345
    o.append(rect(tx0, cy, tx1 - tx0, 150, stroke=INK, sw=1.5))
    o.append(text(tx0 + 14, cy + 24, "USB camera power", 16, weight=600))
    for k, s in enumerate(["From carrier J1 pin 11 (CAM_2V8_SW).", "Cut the red 5 V wire of the camera's", "USB lead and feed it from here.", "The privacy LED is lit whenever the", "camera has power: no software can", "switch it off."]):
        o.append(text(tx0 + 14, cy + 46 + 17 * k, s, 12.5, fill=QUIET if k > 2 else INK))
    o.append(line(cx1, cy + 40, tx0, cy + 40, PWR, 2))
    o.append(dot(cx1, cy + 40, PWR))
    o.append(text(40, H - 24, "The Pico's USB lead goes to the mini USB hub in the pod; the hub goes down one USB cable to the Raspberry Pi 5 or the QCS8550 kit.", 13, fill=QUIET))
    o.append("</svg>")
    return "\n".join(o)


def system():
    W, H = 1600, 790
    o = [f"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 {W} {H}' width='{W}' height='{H}'>", f"<rect width='{W}' height='{H}' fill='white'/>",
         "<defs><marker id='a' viewBox='0 0 10 10' refX='9' refY='5' markerWidth='7' markerHeight='7' orient='auto-start-reverse'><path d='M0 0L10 5L0 10z' fill='#5b6470'/></marker></defs>",
         text(40, 46, "Two cables join the belt-pack computer to the glasses", 24, weight=600),
         text(40, 74, "Bold boxes are our own designs. Everything in the glasses is the same on route A (Raspberry Pi 5) and route B (QCS8550 kit).", 15, fill=QUIET)]

    def box(x, y, w, h, title, lines, ours=False, accent=False):
        o.append(rect(x, y, w, h, stroke=ACC if accent else INK, sw=3 if ours else 1.3, fill="#eaf2fe" if accent else "white"))
        o.append(text(x + w / 2, y + 26, title, 16, "middle", 600))
        for k, s in enumerate(lines):
            o.append(text(x + w / 2, y + 48 + 18 * k, s, 13, "middle", fill=QUIET))

    def arrow(d, label=None, lx=0, ly=0, c="#5b6470", dash=None):
        ds = f" stroke-dasharray='{dash}'" if dash else ""
        o.append(f"<path d='{d}' fill='none' stroke='{c}' stroke-width='2' marker-end='url(#a)'{ds}/>")
        if label:
            o.append(text(lx, ly, label, 12.5, "middle", fill=INK))
    # belt pack
    o.append(rect(30, 110, 360, 640, stroke=EDGE, fill="#f4f6f8"))
    o.append(text(50, 140, "Belt pack", 18, weight=600))
    box(60, 170, 300, 110, "Main computer", ["A: Raspberry Pi 5, 4 GB", "B: Thundercomm C8550 kit (QCS8550)", "runs Aurora OS, apps and the AI"], accent=True)
    box(60, 470, 300, 90, "Battery: power bank", ["A: 5 V USB-C PD, 20,000 mAh", "B: 100 W PD + 20 to 24 V boost"])
    box(60, 590, 300, 90, "Optional, route B", ["Quectel RM520N-GL 5G module", "in the kit's M.2 socket"])
    arrow("M210 470 V284", "power", 245, 380)
    # glasses
    o.append(rect(470, 110, 1100, 640, stroke=EDGE, fill="#f4f6f8"))
    o.append(text(490, 140, "Glasses (printed frame, our PR 21 design)", 18, weight=600))
    o.append(rect(490, 160, 330, 530, stroke=EDGE, fill="none", rx=10))
    o.append(text(505, 184, "Clip-on pod, right arm", 14, weight=600, fill=QUIET))
    box(510, 200, 290, 90, "Display HDMI/AV board", ["comes with the waveguide module", "5 V from the hub (confirm)"])
    box(510, 360, 290, 80, "Mini USB 2.0 hub", ["4 ports"])
    box(510, 520, 290, 100, "Raspberry Pi Pico", ["USB mouse + keys + serial", "bridge to our boards", "(pin map on the next page)"])
    box(900, 180, 300, 90, "Waveguide display", ["right eye, full colour 800 x 480", "Style F (AliExpress)"], accent=True)
    box(1240, 180, 300, 90, "Left eye", ["plain clear lens"])
    box(900, 330, 300, 90, "USB camera + mic", ["front, right camera bay", "power via the I/O carrier"])
    box(900, 470, 300, 100, "I/O carrier (our PCB)", ["4 buttons, fold sensor,", "privacy LED, 2 thermistors"], ours=True)
    box(1240, 470, 300, 100, "Temple touchpad (our flex)", ["Azoteq IQS7211E,", "plugs into carrier J2"], ours=True)
    box(900, 600, 300, 90, "Aurora-Nano-U board", ["our PCB + our IHP__TPU4572 chip", "SPI, left arm"], ours=True)
    box(1240, 600, 300, 90, "BNO085 motion sensor", ["I2C, shares the touchpad bus"])
    # cables
    arrow("M360 215 H510", "HDMI cable, 1 m", 435, 206)
    arrow("M360 255 H440 V400 H510", "USB cable, 1 m", 440, 420)
    arrow("M800 245 H900", "display flex", 850, 236)
    arrow("M655 360 V290", "5 V", 680, 330)
    arrow("M800 390 H850 V375 H900", "USB", 850, 366)
    arrow("M655 440 V520", "USB", 680, 485)
    arrow("M800 545 H900", "24-pin FPC", 850, 536)
    arrow("M800 600 H850 V645 H900", "12-pin FPC", 850, 666)
    arrow("M1200 520 H1240", None)
    arrow("M655 620 V725 H1390 V690", "I2C to the Pico", 1020, 717)
    arrow("M1050 470 V420", "camera 5 V", 1100, 448, c="#c0392b")
    o.append("</svg>")
    return "\n".join(o)


os.makedirs(OUT, exist_ok=True)
for name, fn in (("hookup", hookup), ("system", system)):
    with open(os.path.join(OUT, name + ".svg"), "w") as f:
        f.write(fn())
    print("wrote", name)
