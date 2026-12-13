"""Builds the Aurora G1 chip PDF from the renders: python3 make_pdf.py <render dir> <out.pdf>"""
import sys
from reportlab.lib.pagesizes import A3, landscape
from reportlab.platypus import Table, TableStyle, Paragraph
from reportlab.lib.styles import ParagraphStyle
from reportlab.pdfgen import canvas
from reportlab.lib.colors import HexColor, white

src, out = sys.argv[1], sys.argv[2]
PW, PH = landscape(A3)
ink, grey, acc = HexColor('#15191e'), HexColor('#5b6470'), HexColor('#c2410c')
c = canvas.Canvas(out, pagesize=(PW, PH)); c.setTitle('Aurora G1 glasses chip: 3D design and block guide')
body = ParagraphStyle('b', fontName='Helvetica', fontSize=13.5, leading=18, textColor=ink)
bold = ParagraphStyle('h', parent=body, fontName='Helvetica-Bold')
small = ParagraphStyle('s', parent=body, fontSize=11.5, leading=14.5, textColor=grey)
page = [0]

def header(title, sub=None):
    page[0] += 1
    c.setFillColor(ink); c.setFont('Helvetica-Bold', 24); c.drawString(40, PH - 50, title)
    if sub: c.setFont('Helvetica', 13); c.setFillColor(grey); c.drawString(40, PH - 72, sub)
    c.setFont('Helvetica', 10); c.setFillColor(grey); c.drawRightString(PW - 40, PH - 50, f'Aurora G1 chip · page {page[0]}')
    c.drawString(40, 24, 'Concept from docs/open-source-chip-options.md (PR #13). Block placement and areas are illustrative, not a real layout; die totals follow the doc.')

def image_page(img, title, caption):
    header(title)
    iw = PW - 80; ih = iw * 0.625
    c.drawImage(f'{src}/{img}', 40, PH - 66 - ih, width=iw, height=ih)
    p = Paragraph(caption, body); w, h = p.wrap(PW - 80, 100); p.drawOn(c, 40, PH - 80 - ih - h)
    c.showPage()

def block_table(rows, y_top, col_w=(16, 170, 70, 140, 0)):
    data = [[Paragraph('', bold), Paragraph('Block', bold), Paragraph('Area*', bold), Paragraph('Source', bold), Paragraph('What it does', bold)]]
    styles = [('VALIGN', (0, 0), (-1, -1), 'TOP'), ('LINEBELOW', (0, 0), (-1, 0), 1, ink),
              ('LINEBELOW', (0, 1), (-1, -1), 0.3, HexColor('#d6dae0')), ('TOPPADDING', (0, 0), (-1, -1), 5), ('BOTTOMPADDING', (0, 0), (-1, -1), 5)]
    for i, (col, name, area, srcs, what) in enumerate(rows, 1):
        data.append(['', Paragraph(name, bold), Paragraph(area, body), Paragraph(srcs, small), Paragraph(what, body)])
        styles.append(('BACKGROUND', (0, i), (0, i), HexColor(col)))
    widths = list(col_w[:4]); widths.append(PW - 80 - sum(widths))
    t = Table(data, colWidths=widths); t.setStyle(TableStyle(styles))
    w, h = t.wrap(PW - 80, PH); t.drawOn(c, 40, y_top - h); return h

# ---- page 1: overview ----
header('Aurora G1 glasses chip: 3D design', 'A custom system-on-chip for AI glasses, built from open RISC-V cores, the Aurora-Nano NPU and licensed PHYs, ISP and video IP')
iw = 590; ih = iw * 0.625
c.drawImage(f'{src}/aurora-g1-die-g1.png', PW - 40 - iw, PH - 100 - ih, width=iw, height=ih)
spec = [('Process', 'TSMC N6 (6 nm); N12 for a cheaper first version'), ('Die', 'about 25–35 mm² (drawn 6.0 × 5.0 mm = 30 mm²)'),
        ('CPU', '2 XiangShan cores ~1.8 GHz + 2 small cores, RVA23, Linux'), ('NPU', 'Aurora-Nano, 4–8 TOPS INT8, 1B–3B language models'),
        ('ISP / video', 'licensed; 12 MP photo, 4K30 video, two cameras; H.264/H.265'),
        ('Display', '2D compositor, MIPI DSI for one or two microdisplays'), ('Memory', 'LPDDR4X/5, 2–4 GB stacked on top (PoP)'),
        ('Security', 'OpenTitan root of trust, hardware camera privacy lock'), ('Radios', 'external Wi-Fi/BT; modem outside, or inside in G1-LTE / G1-5G'),
        ('Power', 'under 1 W recording, under 10 mW standby'), ('Price / cost', '$15–25 chip price, about $8–10 to make'),
        ('To build', '$55–100M, 30–40 months, 50–70 people')]
y = PH - 115
for k, v in spec:
    c.setFont('Helvetica-Bold', 12); c.setFillColor(ink); c.drawString(40, y, k)
    c.setFont('Helvetica', 14); c.setFillColor(grey); c.drawString(150, y, v); y -= 27
p = Paragraph('<b>Contents.</b> 2: G1 floorplan in 3D. 3–4: what each block does. 5: the three versions to scale. 6–7: the LTE and 5G modem versions. '
              '8: exploded package. <b>How to read the floorplan:</b> each coloured tile is one function on the silicon; tiles are drawn raised so they read as parts, '
              'and the larger tiles (CPU, NPU, modem) show the main pieces inside them. On a real chip the die is flat, about 0.1 mm of active layers on a silicon base.', body)
w, h = p.wrap(PW - 80, 200); p.drawOn(c, 40, 60)
c.showPage()

image_page('aurora-g1-die-g1.png', 'Aurora G1 floorplan (modem outside)',
           'Compute sits at the top (CPU cluster left, NPU right), camera and video in the middle, and the memory and I/O interfaces on the die edges, '
           'where their bumps and the package wiring are. The always-on island at the right keeps the chip listening for a wake word while everything else is powered off.')

# ---- block guide ----
B = [
 ('#2f5fb3', 'RISC-V CPU cluster', '6.4 mm²', 'Open: XiangShan (big), CVA6 or OpenC906 (small)',
  'Runs Linux, the glasses apps and everything that is not a fixed-function job. Two <b>XiangShan</b> out-of-order cores (~1.8 GHz, RVA23) take the heavy work; '
  'two small <b>CVA6</b> cores handle background tasks at a fraction of the power. The shared <b>L2 cache</b> keeps their data close so they rarely wait on DRAM. Open cores save an Arm licence and royalty.'),
 ('#6a3fb0', 'Aurora-Nano NPU', '6.8 mm²', 'Own design (this repo), Gemmini / NVDLA as references',
  'The part that makes the chip different. Its <b>MAC array</b> does the multiply-adds of neural networks, 4–8 TOPS INT8, enough for a 1B–3B language model and camera vision on the glasses. '
  '<b>Weight</b> and <b>activation SRAM</b> keep model data on-chip, because fetching it from DRAM costs far more energy than the maths. The <b>controller</b> sequences layers and DMA.'),
 ('#c7741e', 'ISP (image signal processor)', '3.3 mm²', 'Licensed (VeriSilicon, Arm Mali-C class)',
  'Turns raw camera sensor data into a clean picture: demosaic, noise reduction, HDR, white balance and lens correction. Sized for a 12 MP photo camera plus the tracking camera, and 4K30 video.'),
 ('#c7741e', 'Video encoder', '1.9 mm²', 'Licensed (Chips&amp;Media, Allegro, VeriSilicon) + patent pools',
  'Compresses video to H.264/H.265 in hardware for recording and live streaming. Doing it in software would take most of the CPU and drain the battery.'),
 ('#b85a2a', 'Display engine', '1.9 mm²', 'Own / open controller',
  'Composes the HUD image from app layers (2D compositor, scaling, colour) and drives one or two microdisplays over MIPI DSI. No 3D gaming GPU: small HUDs do not need one, and no open GPU is production-ready.'),
 ('#2e7d5b', 'Memory controller', '1.5 mm²', 'Licensed (Synopsys, Cadence); LiteDRAM as open reference',
  'Schedules every read and write to the stacked LPDDR4X/5 memory, reorders requests for bandwidth and handles refresh and low-power states.'),
 ('#3d6f63', 'LPDDR5/4X PHY', '2.6 mm²', 'Licensed (analog, node-specific)',
  'The analog circuits that send and receive the high-speed memory signals through the package to the DRAM above. Sits on the die edge under the memory balls.'),
 ('#3d6f63', 'MIPI CSI / DSI PHYs', '1.1 mm²', 'Licensed D-PHY / C-PHY; open controllers',
  'High-speed serial links: CSI-2 brings in the camera streams, DSI sends frames to the displays.'),
 ('#47607a', 'Interconnect + system cache', '1.5 mm²', 'Open (PULP / Chipyard fabrics)',
  'The on-chip network that connects every block to memory, plus a 2 MB shared cache so the NPU, ISP and CPU can pass data without going out to DRAM.'),
 ('#b23a48', 'OpenTitan security', '0.8 mm²', 'Open (lowRISC OpenTitan)',
  'Root of trust: verifies the boot software, stores device keys, and enforces the hardware camera privacy lock so the camera cannot run with the privacy LED off.'),
 ('#47607a', 'Always-on island', '0.7 mm²', 'Own design',
  'Clocks, power switches and a tiny always-powered domain that listens for a wake word or button while the rest of the chip is off; the reason standby can stay under 10 mW.'),
 ('#5b6470', 'Peripherals', '0.6 mm²', 'Open (PULP, OpenTitan peripherals)',
  'I2C, SPI, UART, GPIO and timers for sensors, the touchpad, buttons, the PMIC and the external Wi-Fi/Bluetooth chip.'),
 ('#5b6470', 'USB + I/O PHY', '1.0 mm²', 'Licensed USB PHY; open I/O',
  'USB for charging-case data and development, plus the general-purpose I/O pads.'),
]
header('What each block does (1 of 2)', 'Aurora G1, modem outside. *Areas are illustrative shares of the drawn 30 mm² die.')
block_table(B[:5], PH - 92); c.showPage()
header('What each block does (2 of 2)', 'Interfaces, security and housekeeping. Not on the chip: Wi-Fi/BT radio, 5G modem (in G1), power management IC; all external.')
block_table(B[5:], PH - 92); c.showPage()

image_page('aurora-g1-variants.png', 'Three versions, drawn to scale',
           '<b>G1</b> (30 mm²) keeps the modem outside: the glasses use the phone, Wi-Fi or a small external module. <b>G1-LTE</b> adds about 4 mm² of LTE Cat-1 modem '
           '(doc: 3–5 mm²; total 28–40 mm²). <b>G1-5G</b> adds about 10 mm² of 5G RedCap modem (doc: 8–12 mm²; total 35–47 mm²). '
           'The doc recommends shipping G1 first: Cat-1 inside saves only $2–4 a pair, and 5G inside needs an anchor customer and $140–250M.')
image_page('aurora-g1-die-g1-lte.png', 'Aurora G1-LTE: LTE Cat-1 modem inside',
           'The modem strip on the right edge: a <b>baseband DSP</b> (licensed, e.g. Ceva PentaG2-Lite in Cat-1 configuration) runs the LTE physical layer; '
           '<b>HARQ buffers</b> hold data for retransmission; the <b>RF interface</b> talks to an external LTE transceiver chip. Up to 10 Mbps down / 5 Mbps up: '
           'voice assistant, messages, navigation, photo upload. Adds $80–140M total program cost, 36–48 months, chip price $22–32.')
image_page('aurora-g1-die-g1-5g.png', 'Aurora G1-5G: 5G RedCap modem inside',
           'A larger modem: <b>vector DSPs</b> for the 5G physical layer, <b>L1 accelerators</b> (FFT, LDPC and polar decoding), <b>HARQ buffers</b>, and an '
           '<b>RF interface</b> to an external or licensed 5G transceiver. About 85–150 Mbps down, enough for live video and cloud AI. Adds conformance and carrier '
           'certification ($10–30M) and 5G patent royalties of roughly $15–25 per device. $140–250M program, 48–60 months, chip price $35–50.')
image_page('aurora-g1-package-exploded.png', 'Package, exploded',
           'From the bottom: <b>BGA balls</b> solder the package to the glasses main board; the <b>substrate</b> (a small multi-layer circuit board) fans the die\'s dense '
           'connections out to them; <b>copper micro-bumps</b> join the flipped die to the substrate; the <b>mold cap</b> protects the die and carries through-mold vias; '
           '<b>PoP balls</b> connect the <b>LPDDR5 package</b> stacked on top, so memory sits millimetres from the chip and takes no extra board space. Package about 12 × 12 mm (illustrative).')
c.save()
