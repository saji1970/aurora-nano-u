"""Build docs/poc/aurora-poc-design-and-cost.pdf.

Pages are HTML printed by Chromium (Playwright); the three boards' KiCad schematics are appended as they are.
Inputs: img/system.svg and img/hookup.svg (make_drawings.py), the frame render
hardware/glasses-frame/renders/poc-assembly.png (render/poc.html), the boards' fab renders and the chip layout.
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


OURS = "<span class='ours'>our design</span>"
ROUTE_A = [
    ("1", "Main computer", "Raspberry Pi 5, 4 GB (2 GB at $77.50 also runs the demo)", "belt pack", "110"),
    ("2", "Cooler", "Raspberry Pi Active Cooler", "Pi 5", "5–10"),
    ("3", "Storage", "64 GB microSD, A2", "Pi 5", "10–15"),
    ("4", "Bench power", "official 27 W USB-C supply", "Pi 5", "12–14"),
    ("5", "Battery", "USB-C PD power bank, 20,000 mAh, 5 V 3 A or more", "Pi 5 USB-C", "25–45"),
    ("6", "Display", "array waveguide module, full colour 800 × 480, Style F with HDMI/AV board (AliExpress, Lucky Electronic)", "HDMI from the Pi", "208–230"),
    ("7", "Display cable", "thin micro-HDMI to HDMI, 1 m", "Pi HDMI0 → display board", "6–12"),
    ("8", "USB hub", "mini 4-port USB 2.0 hub board", "Pi USB, one 1 m cable", "6–12"),
    ("9", "Camera + mic", "mini USB (UVC) camera board, 1080p or better, with microphone", "hub; 5 V via the I/O carrier", "15–40"),
    ("10", "Bridge", "Raspberry Pi Pico", "hub", "5–6"),
    ("11", "Head motion", "Adafruit BNO085 breakout", "Pico I2C", "20–26"),
    ("12", "I/O carrier " + OURS, "hardware/io-carrier, 5 boards assembled at JLCPCB (files ready)", "Pico, 24-pin FPC", "60–180"),
    ("13", "Temple touchpad " + OURS, "hardware/temple-touchpad, 5 boards assembled at JLCPCB as 0.4 mm FR4 (flex: $40–85)", "carrier J2", "30–60"),
    ("14", "Aurora-Nano-U board " + OURS, "hardware/nano-u-daughter: 5 bare PCBs already ordered; parts for 2 boards from LCSC; the IHP__TPU4572 chip comes free from the SMACD 2027 run", "Pico, 12-pin FPC", "15–30"),
    ("15", "Leads", "24-, 12- and 6-pin 0.5 mm FPC cables and breakouts, JST SH 6-pin pigtail, 2 × 10 kΩ", "", "10–20"),
    ("16", "Audio", "Bluetooth earbuds you own, or a cheap pair", "Pi Bluetooth", "0–20"),
    ("17", "Frame " + OURS, "hardware/glasses-frame, refitted for the waveguide, one resin set + the clip-on pod, JLC3DP", "", "25–80"),
    ("18", "Left lens", "plain clear lens, or cut acrylic", "frame", "0–10"),
    ("19", "Fixings", "belt pouch, Velcro, cable sleeve, M1.4 screws, tape", "", "15–30"),
    ("20", "Shipping and import buffer", "", "", "40–80"),
]
ROUTE_B = [
    ("1", "Main computer", "Thundercomm TurboX C8550 kit (QCS8550; HDMI out, DP over USB-C, 7 × USB-A, 24 V DC in)", "belt pack", "1,599"),
    ("2", "Display cable", "thin full-size HDMI, 1 m", "kit HDMI → display board", "8–15"),
    ("3", "Battery", "100 W USB-C PD power bank (60–80 Wh) + 20 V PD trigger cable + 20 → 24 V boost module", "kit 24 V DC jack", "78–152"),
    ("4", "Display", "same waveguide module as route A", "", "208–230"),
    ("5", "Glasses electronics", "route A lines 8–15: hub, camera, Pico, BNO085, our I/O carrier, touchpad and Nano-U board, leads", "kit USB-A", "161–374"),
    ("6", "Audio", "wired earbuds on the kit's 3.5 mm jack, or Bluetooth", "kit", "0–15"),
    ("7", "Frame and lens", "route A lines 17–18", "", "25–90"),
    ("8", "Belt box", "3D-printed box or a small camera bag", "", "20–40"),
    ("9", "Shipping and import buffer", "", "", "60–120"),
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
ul, ol { margin: 4pt 0; padding-left: 16pt; } li { margin: 2pt 0; }
"""


def html():
    p = []
    # 1. summary
    p.append(f"""<div class='page'><h1>Aurora glasses proof of concept: design and cost</h1>
<div class='sub'>15 December 2026 · built from the project's own boards, chip, frame and the chosen display · prices in US dollars before tax</div>
<div class='cols'><div>
<p>A wearable POC costs <b>about $620–1,030</b> on a Raspberry Pi 5 (route A) and <b>about $2,160–2,640</b> on the Thundercomm QCS8550 kit (route B).
Both routes use the same glasses, built from our own designs: the <b>I/O carrier</b> (buttons, fold sensor, privacy LED), the <b>temple touchpad</b>,
the <b>Aurora-Nano-U board</b> carrying our <b>IHP__TPU4572 chip</b>, and the 3D-printed <b>frame</b>, plus the chosen waveguide display on the right eye.
Two cables (HDMI and USB) run from the glasses to the computer in a belt pack.</p>
{table(["Route", "Computer in the belt pack", "Parts cost"], [
    ["A: cheapest working demo", "Raspberry Pi 5, 4 GB", "about $620–1,030"],
    ["B: real POC", "Thundercomm C8550 kit (QCS8550, the product's chip family)", "about $2,160–2,640"],
    ["B after A", "add the kit; the glasses carry over", "about $1,770–1,940 more"],
    ["Optional", "Quectel 5G module in the kit", "about $370–470"]])}
<h3>Which part does what</h3>
<ul><li><b>The Pi 5 or the QCS8550 kit is the brain</b>: it runs Aurora OS, the apps and the AI, and sends the picture out of its HDMI port.</li>
<li><b>Our Aurora-Nano-U chip is a small AI helper</b> (wake word, simple gestures), not a replacement for the Qualcomm chip. It talks SPI to the Pico.</li>
<li><b>Our I/O carrier and touchpad</b> are the glasses' controls. A $5 Raspberry Pi Pico in a clip-on pod bridges them, and the Nano-U board, to USB.</li>
<li><b>Why our boards have no HDMI:</b> they are drawn for the final glasses, where the Qualcomm chip drives the display directly (MIPI DSI). In the POC, HDMI comes from the Pi or the kit.</li></ul>
</div><div>
<div class='box'><b>Buy first, about $350–540</b> (used on both routes, nothing wasted)
<ol><li>Waveguide display, Style F with HDMI board, about $208. Ask the seller for the size drawing, the HDMI board's power input and the HDMI resolutions it accepts.</li>
<li>I/O carrier and touchpad, assembled at JLCPCB (files ready), about $90–240.</li>
<li>Parts for 2 Nano-U boards (bare PCBs already ordered), about $15–30.</li>
<li>Pico, BNO085, FPC leads and breakouts, about $35–50.</li></ol>
Then the Raspberry Pi 5 kit (about $160–185) for the first wearable demo. Buy the $1,599 QCS8550 kit when there is money for it.</div>
<img class='full' style='margin-top:6pt;max-height:62mm;object-fit:contain' src='{A("docs/poc/img/poc-assembly.png")}'>
<div class='cap'>The POC glasses: our frame, I/O carrier, touchpad and Nano-U board in place (full page later).</div>
</div></div></div>""")
    # 2. system diagram
    p.append(f"""<div class='page'><h2>How everything connects</h2>
<img class='full' src='{A("docs/poc/img/system.svg")}'>
<p class='note'>Route A and route B differ only inside the belt pack. The display's HDMI/AV board, the USB hub and the Pico ride in a small printed pod clipped to the right arm,
because the arm itself is filled by the I/O carrier and touchpad. The Nano-U board sits in the left arm; its 12-pin FPC runs across the top of the front.</p></div>""")
    # 3. hookup
    p.append(f"""<div class='page'><img class='full' style='height:168mm;object-fit:contain' src='{A("docs/poc/img/hookup.svg")}'>
<p class='note' style='font-size:8.5pt;margin:0'>No board needs changing for the POC: the carrier's J1 is used as drawn through a 24-pin FPC breakout, and its "+1V8" rail runs at 3.3 V (every part on it is rated for it).
The touchpad has a JST SH plug and the carrier a 6-pin FPC socket, so one hand-made lead joins them; rev B of either board should use the same connector.
The Pico's 3.3 V output (300 mA) feeds the carrier, touchpad, BNO085 and the Nano-U board's I/O; the Nano-U board makes its own 3.3 V and 1.2 V from 5 V.</p></div>""")
    # 4. assembly render
    p.append(f"""<div class='page'><h2>The glasses with every part in place</h2>
<img class='full' style='max-height:150mm;object-fit:contain' src='{A("docs/poc/img/poc-assembly.png")}'>
<p class='note'>Rendered from the frame CAD (hardware/glasses-frame, PR 21), with our boards shown using their own KiCad renders. The frame front is still the birdbath version; it gets refitted once the
waveguide drawing arrives, and the waveguide and projector sizes here are estimates. The 501045 battery bays in the ear pieces are for the final glasses: in the POC the power bank in the belt pack powers everything.
Only the right camera bay is used (USB camera); the left bay is for the kit's tracking camera later.</p></div>""")
    # 5. our boards and chip
    p.append(f"""<div class='page'><h2>Our boards and chip</h2>
<div class='cols'><div>
<img style='height:40mm' src='{A("docs/poc/img/io_carrier.png")}'><div class='cap'><b>I/O carrier</b>, 55 × 16 × 0.8 mm, top: 4 buttons, 24-pin J1, 6-pin J2 for the touchpad, Hall sensor, privacy switch.</div>
<img style='height:52mm' src='{A("hardware/nano-u-daughter/fab/render_labeled.png")}'><div class='cap'><b>Aurora-Nano-U board</b>, 36 × 13 × 0.8 mm, with the chip fitted (QFN-24).</div>
<img style='height:30mm' src='{A("docs/poc/img/touchpad.png")}'><div class='cap'><b>Temple touchpad</b>, 71 × 12 mm, Azoteq IQS7211E on the board.</div>
</div><div style='flex:0.8'>
<img style='height:110mm' src='{A("tapeout/ihp-open-silicon/IHP__TPU4572/doc/layout.png")}'><div class='cap'><b>IHP__TPU4572 (Aurora-Nano-U)</b>, 2 × 2 mm on IHP SG13G2: DRC clean, LVS matched, timing met.
Entered in the free SMACD 2027 challenge (paper and repo due 19 Feb 2027). If it wins, 5 packaged chips arrive with IHP's next open run, likely late 2027; until then the Nano-U board is fitted and tested without the chip.</div>
</div></div></div>""")
    # 6. BOMs
    p.append(f"""<div class='page'><h2>Route A: cheapest working demo on a Raspberry Pi 5, about $620–1,030</h2>
{table(["#", "Part", "Exactly what", "Plugs into", "USD"], ROUTE_A, ["", "Total", "", "", "about 620–1,030"], ["3%", "17%", "52%", "18%", "10%"])}
<p class='note'>Raspberry Pi 5 prices rose three times in 2026 because of the memory shortage: 4 GB is now $110 (checked 15 Dec 2026). No soldering iron or meter yet? Add about $50–80.
Software: Raspberry Pi OS with our Aurora agent (os/agent-core) and a small local model through llama.cpp; our Android shell needs an unofficial Android build for the Pi 5, so it is optional on this route.</p></div>""")
    p.append(f"""<div class='page'><h2>Route B: the real POC on the Qualcomm QCS8550 kit, about $2,160–2,640</h2>
{table(["#", "Part", "Exactly what", "Plugs into", "USD"], ROUTE_B, ["", "Total", "", "", "about 2,160–2,640"], ["3%", "17%", "52%", "18%", "10%"])}
<p class='note'>The kit's QCS8550 is the modem-less twin of the QCM8550 in the final design, so Aurora OS and drivers written here carry over to the custom board. Kit price checked on thundercomm.com, 15 Dec 2026.
The kit takes 24 V DC and a USB-C power bank gives at most 20 V, hence the boost module: confirm the kit's input range in its hardware guide before buying these.
Optional: Quectel RM520N-GL 5G in the kit's M.2 socket, about $370–470 (a phone hotspot does the same for a demo). Bench tools for power and heat measurements (about $2.4k–3.7k, see docs/build-plan.md) can wait.</p></div>""")
    # 7. build order
    p.append("""<div class='page'><h2>Build order</h2><div class='cols'><div><ol>
<li><b>Order the display</b> and ask the seller for the size drawing, the HDMI board's power input (5 V USB assumed) and the HDMI resolutions it accepts.</li>
<li><b>Order the I/O carrier and touchpad at JLCPCB</b> with assembly. If LCSC is out of the IQS7211E, add DigiKey part IQS7211E001QNR through JLCPCB Global Sourcing.</li>
<li><b>Order Nano-U board parts</b> for the 5 bare PCBs already on the way, plus the Pico, BNO085, mini hub, USB camera, FPC cables and breakouts.</li>
<li><b>Bench test on a laptop:</b> wire the Pico to the carrier, touchpad and BNO085 as on the hookup page; the touchpad moves the cursor, the buttons act as keys. Plug the display into the laptop's HDMI.</li>
<li><b>Buy the Raspberry Pi 5 kit</b>; install Raspberry Pi OS, set the HDMI mode for the display, run os/agent-core with a small model.</li>
<li><b>Refit and print the frame</b> to the display drawing (one value in frame.py), plus the clip-on pod. Fit everything.</li>
<li><b>Wear it:</b> Pi and power bank in the belt pouch, HDMI and USB up to the pod.</li>
<li><b>Route B later:</b> move the same two cables to the QCS8550 kit, add the 24 V power parts, port Aurora OS to the kit's Android.</li>
<li><b>When the chip arrives:</b> fit it to a Nano-U board; the Pico already has its pins wired.</li></ol></div><div>
<h3>Still to write (software, no cost)</h3><ul><li>One Pico program that does all of it: touchpad mouse, buttons as keys, BNO085 and Nano-U over USB serial. Today the touchpad script and the chip test script are separate and use other pins.</li></ul>
<h3>Open risks</h3><ul>
<li>The display's real size, weight and power are unknown until its drawing and the part arrive; the frame front and the pod depend on them.</li>
<li>800 × 480 is small: the Aurora shell needs large text.</li>
<li>The touchpad's sensitivity through the printed plastic is untested.</li>
<li>The Nano-U chip exists only if the SMACD entry wins; the paid IHP run is the fallback (about €4k–11k).</li>
<li>Nothing here has been assembled yet; ranges are estimates except where a check date is given.</li></ul>
<h3>Appendix</h3><p>The next pages are the KiCad schematics of our three boards, exactly as in the repository (fab/ folders).</p></div></div></div>""")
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
    w.add_metadata({"/Title": "Aurora glasses POC: design and cost"})
    with open(OUT, "wb") as f:
        w.write(f)
    print(OUT, len(w.pages), "pages")


if __name__ == "__main__":
    sys.exit(main())
