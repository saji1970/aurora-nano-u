"""Build docs/poc/aurora-poc-design-and-cost.pdf.

Pages are HTML printed by Chromium (Playwright); the three boards' KiCad schematics are appended as they are.
Inputs: img/system.svg and img/hookup.svg (make_drawings.py), the standalone frame renders
img/poc-standalone-right.png and -left.png (cropped from hardware/glasses-frame/render/render_standalone.sh),
the boards' fab renders and the chip layout.
Run from the repository root: python3 docs/poc/make_pdf.py
"""
import os
import subprocess
import sys

from pypdf import PdfReader, PdfWriter

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
HERE = os.path.join(ROOT, "docs", "poc")
OUT = os.path.join(HERE, "aurora-poc-design-and-cost.pdf")
A = lambda p: "file://" + os.path.join(ROOT, p)

SCHEMATICS = [
    ("I/O carrier", "hardware/io-carrier/fab/aurora_io_carrier_schematic.pdf"),
    ("Aurora-Nano-U daughter board", "hardware/nano-u-daughter/fab/aurora_nano_u_daughter_schematic.pdf"),
    ("Temple touchpad", "hardware/temple-touchpad/fab/aurora_temple_touchpad_schematic.pdf"),
]


def table(head, rows, total=None, widths=None):
    h = "".join(f"<th style='width:{w}'>{c}</th>" if widths else f"<th>{c}</th>" for c, w in zip(head, widths or head))
    b = "".join("<tr>" + "".join(f"<td>{c}</td>" for c in r) + "</tr>" for r in rows)
    if total:
        b += "<tr class='tot'>" + "".join(f"<td>{c}</td>" for c in total) + "</tr>"
    return f"<table><thead><tr>{h}</tr></thead><tbody>{b}</tbody></table>"


OURS = "<span class='ours'>ours</span>"
NEW = "<span class='ours'>ours, new</span>"
BOM = [
    ("1", "Development kit", "Lantronix Open-Q 6490 dev kit, LOQ-6490-EVK-BI (SoM 4 GB, IMX577 + OV9282 cameras, power supply). Aurora OS runs on it from week 1; its carrier is the reference for ours; its IMX577 goes into the glasses", "2,050"),
    ("2", "Computer", "Lantronix Open-Q 6490CS SoM for the glasses, 8 GB / 64 GB (4 GB is listed at $362.93), 47 × 35 × 2.72 mm LGA", "363–450"),
    ("3", "Aurora compute carrier " + NEW, "8-layer, 0.8 mm, 5 boards, assembled with the SoM's LGA (X-ray checked), JLCPCB or PCBWay", "400–1,000"),
    ("4", "Carrier parts, 2 boards", "TI TPS65132-class +5.6 V / −5 V display supply, Hirose BM23 40-pin display connector, Wi-Fi 6 + BT module (Quectel FC6xE class), TI BQ25620 charger, BQ27427 fuel gauge, ST LSM6DSV16X IMU, 2 PDM mics, MAX98357A amp + 8 × 15 mm speaker, FPC and USB-C connectors", "55–110"),
    ("5", "Display", "0.49 in 1920 × 1080 full-colour micro-OLED (SeeYA SY049LDM03 class, 3,000 nits, MIPI DSI) in a birdbath optic, bought as a module with its HDMI adapter board so it can be tested on a laptop first (Tindie / DisplayModule; price is an estimate)", "250–450"),
    ("6", "Display flex " + NEW, "2-layer flex with 100 Ω pairs, panel to carrier J4 (about 6 cm), 5 pieces", "30–60"),
    ("7", "Camera", "IMX577 from the dev kit + a 20 cm CSI flex extension", "10–25"),
    ("8", "I/O carrier " + OURS, "hardware/io-carrier, 5 assembled at JLCPCB (files ready)", "60–180"),
    ("9", "Temple touchpad " + OURS, "hardware/temple-touchpad, 5 assembled at JLCPCB", "30–60"),
    ("10", "Aurora-Nano-U board " + OURS, "parts for 2 of the 5 bare PCBs already ordered; the IHP__TPU4572 chip comes from the SMACD 2027 run", "15–30"),
    ("11", "Batteries", "one 602628-class cell in the left arm + two 501045 in the ear pieces, each with protection", "15–30"),
    ("12", "Cooling", "graphite sheet and a 0.3 mm aluminium spreader on the left arm's outer wall", "10–20"),
    ("13", "Frame " + OURS, "hardware/glasses-frame, standalone variant (taller arms), resin, 2–3 iterations at JLC3DP", "80–200"),
    ("14", "Leads", "24- and 12-pin 0.5 mm FPC cables, touchpad adapter lead", "10–20"),
    ("15", "Shipping and import buffer", "", "150–300"),
]
PERF = [
    ("CPU", "8 cores: 1 × 2.7 GHz + 3 × 2.4 GHz (Cortex-A78 class) + 4 × 1.8 GHz", "8 cores: 1 × 3.2 GHz Cortex-X3 + 4 big + 3 small", "4 × 1.8 GHz Cortex-A55"),
    ("Graphics", "Adreno 643", "Adreno 740", "Mali-G52"),
    ("AI engine", "12.5 TOPS", "about 48 TOPS", "0.8 TOPS"),
    ("Roughly, against the QCS8550", "CPU about half, graphics about a third, AI about a quarter", "100 %", "CPU about a fifth, AI under 2 %"),
    ("AI assistant on the glasses", "small models (1–3 B) on the device; larger answers over Wi-Fi", "7 B-class models on the device", "very small models only"),
    ("Fits in the arm", "yes, on our carrier", "no (kit 2× too big)", "yes"),
]
CSS = """
@page { size: A4 landscape; margin: 14mm 16mm; }
body { font-family: Helvetica, Arial, sans-serif; color: #1b1f24; font-size: 10pt; line-height: 1.32; margin: 0; }
h1 { font-size: 24pt; margin: 0 0 4pt; } h2 { font-size: 16pt; margin: 0 0 8pt; } h3 { font-size: 12pt; margin: 12pt 0 4pt; }
.sub { color: #5b6470; font-size: 11pt; margin-bottom: 10pt; }
.page { page-break-after: always; } .page:last-child { page-break-after: auto; }
table { border-collapse: collapse; width: 100%; font-size: 8.6pt; margin: 6pt 0; }
th { text-align: left; background: #eef1f5; border-bottom: 1.5px solid #9aa3ad; padding: 4pt 6pt; }
td { border-bottom: 1px solid #dde2e8; padding: 2.4pt 5pt; vertical-align: top; }
td:last-child, th:last-child { text-align: right; white-space: nowrap; }
tr.tot td { font-weight: 700; border-top: 1.5px solid #9aa3ad; border-bottom: none; }
.ours { display: inline-block; font-size: 7.5pt; font-weight: 700; color: #1f6feb; border: 1px solid #1f6feb; border-radius: 3pt; padding: 0 3pt; margin-left: 3pt; }
img.full { width: 100%; } .note { color: #5b6470; font-size: 9.5pt; }
.cols { display: flex; gap: 14pt; } .cols > div { flex: 1; }
.box { border: 1px solid #c9ced6; border-radius: 6pt; padding: 8pt 10pt; }
.cap { font-size: 9.5pt; color: #5b6470; margin-top: 2pt; }
.perf td:last-child, .perf th:last-child { text-align: left; white-space: normal; }
ul, ol { margin: 4pt 0; padding-left: 16pt; } li { margin: 2pt 0; }
"""


def html():
    p = []
    p.append(f"""<div class='page'><h1>Aurora glasses proof of concept: self-contained, Qualcomm inside</h1>
<div class='sub'>15 December 2026 · no phone, no belt pack: computer, battery, display, camera, touchpad, our boards and our chip all sit in the frame · US dollars before tax</div>
<div class='cols'><div>
<p>The POC is a pair of glasses that works on its own. A <b>Qualcomm QCS6490</b> computer-on-module sits on our new <b>Aurora compute carrier</b> in the left arm with the battery.
The right arm holds our <b>I/O carrier</b>, <b>temple touchpad</b> and <b>Aurora-Nano-U board</b> with our <b>IHP__TPU4572 chip</b>.
A 1080p full-colour micro-OLED in a birdbath optic is on the left eye, driven straight from the Qualcomm module, and a 12 MP camera is in the right corner. It runs Aurora OS on Android 13 and reaches the internet over its own Wi-Fi.</p>
{table(["", "USD"], [["Parts, with the $2,050 development kit (recommended)", "about 3,600–5,000"], ["Parts without the kit (riskier bring-up)", "about 1,600–3,000"], ["Time to a wearable demo", "about 12–14 weeks"]])}
<h3>Which part does what</h3><ul>
<li><b>QCS6490 module</b>: the brain. Android 13, Aurora OS, apps, the AI assistant, camera, Wi-Fi.</li>
<li><b>Aurora compute carrier</b> (new, ours): holds the module and connects everything: display, camera, battery charging, Wi-Fi, sound and our boards.</li>
<li><b>Aurora-Nano-U chip</b> (ours): a small, very low-power AI helper (wake word, gestures). It does not replace the Qualcomm chip.</li>
<li><b>I/O carrier and touchpad</b> (ours): buttons, touch control, fold sensor, privacy light, magnetic charging pads.</li></ul>
</div><div>
<div class='box'><b>Buy first, about $2,300–2,500</b>: the Lantronix Open-Q 6490 development kit ($2,050) and the 0.49 in micro-OLED birdbath module (about $250–450).
The kit lets Aurora OS run on the real chip from week 1, gives you the module's pin map and reference carrier through Lantronix's Tech Portal, and its camera goes into the glasses.
Then about $500–1,100 for our carrier boards and the module, and about $350–700 for the rest.</div>
<img class='full' style='margin-top:6pt;max-height:70mm;object-fit:contain' src='{A("docs/poc/img/poc-standalone-right.png")}'>
<div class='cap'>The self-contained glasses (rendered from the frame CAD; full pages later).</div>
</div></div></div>""")
    p.append(f"""<div class='page'><h2>How everything connects</h2>
<img class='full' style='max-height:150mm;object-fit:contain' src='{A("docs/poc/img/system.svg")}'>
<p class='note'>The micro-OLED takes MIPI DSI directly (4 lanes, 1 Gbps each), so the module drives it with no HDMI bridge: 1920 × 1080 at 60 Hz fits without compression, and the panel can also scale 960 × 540 up 2× to save graphics power.
The carrier makes the panel's +5.6 V and −5 V and switches 1.8 V, +5.6 V and −5 V on in the order the datasheet asks. The panel uses about 0.5 W at full brightness. Its datasheet is under the maker's NDA, so its pin map is kept out of this public document.
Charging is through the I/O carrier's magnetic pogo pads, which already carry USB and VBUS on its 24-pin connector.</p></div>""")
    p.append(f"""<div class='page'><img class='full' style='height:170mm;object-fit:contain' src='{A("docs/poc/img/hookup.svg")}'></div>""")
    p.append(f"""<div class='page'><h2>Right side: controls, our chip, camera</h2>
<img class='full' style='max-height:150mm;object-fit:contain' src='{A("docs/poc/img/poc-standalone-right.png")}'>
<p class='note'>Right arm, 12 × 34 mm: the touchpad under a 1 mm outer wall, the I/O carrier behind it, the Aurora-Nano-U board below the carrier.
Boards are shown with their own KiCad renders. The birdbath optic is drawn at an estimated size (42 × 36 × 22 mm); the front gets refitted to the real module once it arrives.</p></div>""")
    p.append(f"""<div class='page'><h2>Left side: the Qualcomm computer, battery and display</h2>
<img class='full' style='max-height:150mm;object-fit:contain' src='{A("docs/poc/img/poc-standalone-left.png")}'>
<p class='note'>Left arm, 13 × 40 mm: our compute carrier (56 × 37 mm) with the QCS6490 module (47 × 35 mm, drawn to Lantronix's size), a 3.8 V cell behind it, and a second cell in each ear piece.
The arms are taller and thicker than a normal pair of glasses: this is a working prototype, not the final shape. CAD: <i>FRAME_VARIANT=standalone python3 frame.py</i>; every part was checked for collisions.</p></div>""")
    p.append(f"""<div class='page'><h2>Speed, battery and heat: honest numbers</h2>
<div class='perf'>{table(["", "QCS6490 (this POC)", "QCS8550 (the product's chip family)", "Rockchip RK3566 (Radxa ZERO 3W, not chosen)"], PERF, None, ["18%", "30%", "28%", "24%"])}</div>
<div class='cols' style='margin-top:8pt'><div><h3>Battery</h3><p>About 1,050 mAh at 3.8 V, about 4 Wh, in three cells. The module, display and camera draw about 4–5 W while in use,
so expect <b>about 45–60 minutes</b> of demo per charge. Charge between meetings on the magnetic pads; a power bank on the pads gives longer sessions.</p>
<h3>Heat</h3><p>4–5 W in a plastic arm makes it warm: the module slows itself down when hot. A graphite sheet and an aluminium plate spread the heat;
plan demos of 10–15 minutes at a time.</p></div><div><h3>What it shows investors</h3><ul>
<li>A self-contained pair of glasses on a current Qualcomm chip, running our own OS, with no phone.</li>
<li>Our own boards and our own AI chip in it.</li><li>Camera, voice, assistant, touch control and a full-colour display working together.</li></ul>
<h3>What it does not show yet</h3><ul><li>The final size, weight and all-day battery: those need the custom QCM8550 board and custom cells.</li>
<li>5G: the QCS6490 has no modem (Wi-Fi only).</li></ul>
<p class='note'>QCS6490 figures from Lantronix's product page; QCS8550 and RK3566 figures and the ratios are approximate, from public specifications.</p></div></div></div>""")
    p.append(f"""<div class='page'><h2>Our boards and chip</h2>
<div class='cols'><div>
<img style='height:40mm' src='{A("docs/poc/img/io_carrier.png")}'><div class='cap'><b>I/O carrier</b>, 55 × 16 × 0.8 mm: 4 buttons, 24-pin J1, 6-pin J2 for the touchpad, Hall sensor, privacy switch.</div>
<img style='height:52mm' src='{A("hardware/nano-u-daughter/fab/render_labeled.png")}'><div class='cap'><b>Aurora-Nano-U board</b>, 36 × 13 × 0.8 mm, with the chip fitted (QFN-24).</div>
<img style='height:30mm' src='{A("docs/poc/img/touchpad.png")}'><div class='cap'><b>Temple touchpad</b>, 71 × 12 mm, Azoteq IQS7211E on the board.</div>
</div><div style='flex:0.8'>
<img style='height:95mm' src='{A("tapeout/ihp-open-silicon/IHP__TPU4572/doc/layout.png")}'><div class='cap'><b>IHP__TPU4572 (Aurora-Nano-U)</b>, 2 × 2 mm on IHP SG13G2: DRC clean, LVS matched, timing met.
Entered in the free SMACD 2027 challenge; if it wins, chips arrive with IHP's next open run, likely late 2027. Until then the Nano-U board is fitted and tested without the chip.</div>
<div class='box' style='margin-top:6pt'><b>Aurora compute carrier (new)</b>: about 56 × 37 mm, 8 layers. Carries the QCS6490 module, Wi-Fi 6/BT, display power, charger, fuel gauge, IMU, mics, speaker amp,
and connectors J1 (I/O carrier), J2 (Nano-U), J3 (camera), J4 (display, MIPI DSI), J5 (battery), J6 (USB-C). Drawn in KiCad with the same flow as our other boards once the module's pin map is in hand.</div>
</div></div></div>""")
    p.append(f"""<div class='page'><h2>Parts and cost: about $3,600–5,000</h2>
{table(["#", "Part", "Exactly what", "USD"], BOM, ["", "Total", "", "about 3,600–5,000"], ["3%", "20%", "65%", "12%"])}
<p class='note'>Checked 15 Dec 2026 on Lantronix's store: dev kit $2,050, SoM $362.93 (4 GB). Everything else is an estimate. Without the dev kit the total is about $1,600–3,000,
but then the module's pin map and software have to come from Lantronix support and the camera must be bought separately. Basic tools (fine soldering iron, hot air, microscope) add about $80–150 if you have none.</p></div>""")
    p.append("""<div class='page'><h2>Build plan, about 12–14 weeks</h2><div class='cols'><div><ol>
<li><b>Week 0–1:</b> order the dev kit and the micro-OLED birdbath module; register on Lantronix's Tech Portal for the module's hardware guide; ask the display seller for the optic's drawing.</li>
<li><b>Weeks 1–4:</b> Aurora OS on the dev kit; our touchpad driver and the Nano-U board on the kit's I2C and SPI. This is already a bench demo.</li>
<li><b>Weeks 2–6:</b> design the Aurora compute carrier in KiCad from the kit's reference; order the I/O carrier and touchpad boards.</li>
<li><b>Weeks 6–9:</b> carrier made and assembled (8 layers, LGA with X-ray); refit the frame to the display drawing and print it.</li>
<li><b>Weeks 9–12:</b> bring-up on our carrier (power, display bridge, camera, Wi-Fi), then assemble the glasses.</li>
<li><b>Weeks 12–14:</b> demo polish: Aurora shell sized for 1920 × 1080, assistant, camera, touch.</li></ol></div><div>
<h3>Open risks</h3><ul>
<li>The module's pin map and reference carrier are on Lantronix's Tech Portal, not public: the carrier design waits for that.</li>
<li>The birdbath optic's exact size is unknown until it arrives; birdbath optics pass only part of the panel's 3,000 nits, so the image suits indoor demos best.</li>
<li>8-layer boards with an LGA module are a step up from our 2-layer boards; one re-spin is possible.</li>
<li>Battery life (about 45–60 min) and heat limit demo length.</li>
<li>The Nano-U chip exists only if the SMACD 2027 entry wins.</li></ul>
<h3>Appendix</h3><p>The next pages are the KiCad schematics of our three existing boards, exactly as in the repository.</p></div></div></div>""")
    return f"<!doctype html><html><head><meta charset='utf-8'><style>{CSS}</style></head><body>{''.join(p)}</body></html>"


def main():
    tmp = os.path.join(HERE, "_build")
    os.makedirs(tmp, exist_ok=True)
    src, body = os.path.join(tmp, "poc.html"), os.path.join(tmp, "body.pdf")
    with open(src, "w") as f:
        f.write(html())
    js = ("const { chromium } = require('playwright');(async()=>{const b=await chromium.launch();const p=await b.newPage();"
          f"await p.goto('file://{src}');await p.waitForLoadState('networkidle');"
          f"await p.pdf({{path:'{body}',format:'A4',landscape:true,printBackground:true,preferCSSPageSize:true}});await b.close();}})();")
    subprocess.run(["node", "-e", js], check=True, cwd=os.environ.get("NODE_DIR", os.path.join(ROOT, "hardware", "glasses-frame", "render")))
    w = PdfWriter()
    for pg in PdfReader(body).pages:
        w.add_page(pg)
    for name, path in SCHEMATICS:
        start = len(w.pages)
        for pg in PdfReader(os.path.join(ROOT, path)).pages:
            w.add_page(pg)
        w.add_outline_item(f"Schematic: {name}", start)
    w.add_metadata({"/Title": "Aurora glasses POC: self-contained design and cost"})
    with open(OUT, "wb") as f:
        w.write(f)
    print(OUT, len(w.pages), "pages")


if __name__ == "__main__":
    sys.exit(main())
