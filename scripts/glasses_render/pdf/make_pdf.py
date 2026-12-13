import sys
from reportlab.lib.pagesizes import A3, landscape
from reportlab.pdfgen import canvas
from reportlab.lib.colors import HexColor
src, out = sys.argv[1], sys.argv[2]
PW, PH = landscape(A3)
c = canvas.Canvas(out, pagesize=(PW, PH)); c.setTitle('Aurora smart glasses: 3D design (QCM8550)')
ink, grey, acc = HexColor('#15191e'), HexColor('#5b6470'), HexColor('#c2410c')
pages = [
 ('assembled', 'Assembled view', 'Overall 152 W × 186 D × 48 H mm (arms open). QCM8550 main board in the right arm; radio board in the left. About 65–85 g.'),
 ('exploded', 'Exploded view', 'Main board 65 × 17 mm (QCM8550 15.6 × 14.0 mm, 16 GB LPDDR5X on top). Radio board 60 × 13 mm. Battery 46 × 10 × 6 mm per arm. Projectors 6 × 6 × 10 mm.'),
 ('front', 'Front view', '12 MP RGB camera and privacy LED on the wearer\'s right, tracking camera on the left. Lenses 50 × 38 mm, bridge 18 mm.'),
 ('elev', 'Front elevation, dimensioned', 'Frame front 152 × 48 mm. Right arm 19.7 mm tall at the hinge to hold the 17 mm main board; left arm 17.1 mm.'),
 ('side', 'Right arm, dimensioned', 'Arm 177 mm long, 19.7 mm tall over the main board, tapering to 13.6 mm behind it. Main board 65 × 17 mm; battery 46 × 10 × 6 mm cell.'),
 ('top', 'Top view, dimensioned', 'Overall width 152 mm, depth 186 mm, 134.9 mm between the arms, arms 6.5 mm thick.'),
]
# cover / summary page
c.setFillColor(ink); c.setFont('Helvetica-Bold', 34); c.drawString(50, PH - 80, 'Aurora smart glasses: 3D design')
c.setFont('Helvetica', 16); c.setFillColor(grey)
c.drawString(50, PH - 108, 'Concept renders and dimension drawings, updated for the Qualcomm QCM8550 main board. December 2026. All sizes in mm, planning estimates.')
rows = [('Overall (arms open)', '152 W × 186 D × 48 H'), ('Frame front', '152 × 48'), ('Lens opening', '50 × 38'), ('Bridge', '18'),
 ('Arm length', '177'), ('Right arm height', '19.7 at the hinge, 13.6 behind the board'), ('Left arm height', '17.1'), ('Arm thickness', '6.5'),
 ('Main board (right arm)', '65 × 17, 10–12 layer HDI, both sides'), ('SoC', 'Qualcomm QCM8550, 15.6 × 14.0, 5G modem on die, 16 GB LPDDR5X PoP'),
 ('Radio board (left arm)', '60 × 13: RF front end, Wi-Fi 7/BT, charger, audio'), ('Battery', '46 × 10 × 6 per arm, ~1.3 Wh each'),
 ('microLED projector', '6 × 6 × 10 per side'), ('Touchpad', '55 × 12, right arm'), ('Cameras', 'RGB 7 × 7 × 5, tracking 5 × 5 × 4'), ('Weight', 'about 65–85 g')]
y = PH - 170
c.setFont('Helvetica-Bold', 18); c.setFillColor(ink); c.drawString(50, y, 'Key dimensions'); y -= 30
for k, v in rows:
    c.setFont('Helvetica-Bold', 13); c.setFillColor(ink); c.drawString(50, y, k)
    c.setFont('Helvetica', 13); c.setFillColor(grey); c.drawString(250, y, v); y -= 22
c.drawImage(f'{src}/assembled.png', 640, 70, width=520, height=325)
c.setFont('Helvetica', 12); c.setFillColor(grey)
c.drawString(50, 50, 'Contents: assembled, exploded, front, dimensioned front elevation, dimensioned right arm, dimensioned top view.')
c.showPage()
for i, (m, t, cap) in enumerate(pages, 2):
    c.setFillColor(ink); c.setFont('Helvetica-Bold', 22); c.drawString(40, PH - 48, t)
    c.setFont('Helvetica', 11); c.setFillColor(grey); c.drawRightString(PW - 40, PH - 48, f'Aurora smart glasses · page {i}')
    iw = PW - 80; ih = iw * 0.625
    c.drawImage(f'{src}/{m}.png', 40, PH - 70 - ih, width=iw, height=ih)
    c.setStrokeColor(acc); c.setLineWidth(2); c.line(40, PH - 82 - ih, 80, PH - 82 - ih)
    c.setFont('Helvetica', 13); c.setFillColor(ink); c.drawString(40, PH - 102 - ih, cap)
    c.showPage()
c.save()
