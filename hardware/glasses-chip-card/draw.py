"""The routed card, both faces, with the parts named: python3 draw.py -> card.png (needs route/top.png and bottom.png from KiCad)."""
import json
from PIL import Image, ImageDraw, ImageFont

FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans%s.ttf"
font = lambda size, bold=False: ImageFont.truetype(FONT % ("-Bold" if bold else ""), size)
NAMES = {"U1": "our chip", "U4": "storage", "U5": "camera\nbridge", "Y1": "clock", "U8": "1.8 V", "U9": "1.2 V", "U6": "3.0 V", "L1": "coil", "L3": "coil",
         "U2": "memory", "U3": "memory", "U7": "reset", "J1": "plug, 100 pins", "J2": "plug, 100 pins"}
boxes = {b[0]: (b[1], b[3] or b[2]) for b in json.load(open("placement.json"))["boxes"]}
W = 2000
out = Image.new("RGB", (W + 120, 2 * 1112 + 420), "white")
d = ImageDraw.Draw(out)
d.text((60, 40), "Our chip card, wired (27 × 15 mm)", font=font(54, True), fill="#1a1c20")
y = 150
for side, file, title in (("F", "top", "Outer face"), ("B", "bottom", "Face with the plugs (seen from below)")):
    im = Image.open("route/%s.png" % file).convert("RGB")
    im = im.crop(im.getbbox()).resize((W, W * 15 // 27))
    im = Image.blend(im, Image.new("RGB", im.size, "white"), 0.25)
    d.text((60, y), title, font=font(36), fill="#555b66")
    out.paste(im, (60, y + 60))
    s = W / 27
    for ref, name in NAMES.items():
        if boxes[ref][0] != side:
            continue
        x0, y0, x1, y1 = boxes[ref][1]
        if side == "B":
            x0, x1 = 27 - x1, 27 - x0
        box = [60 + x0 * s, y + 60 + max(y0, 0) * s, 60 + x1 * s, y + 60 + min(y1, 15) * s]
        d.rectangle(box, outline="#ff7a1a", width=5)
        f = font(24 if (x1 - x0) < 3 else 38, True)
        mid = ((box[0] + box[2]) / 2, (box[1] + box[3]) / 2)
        t = d.multiline_textbbox(mid, name, font=f, anchor="mm", align="center")
        d.rounded_rectangle([t[0] - 10, t[1] - 7, t[2] + 10, t[3] + 7], 8, fill="white")
        d.multiline_text(mid, name, font=f, fill="#1a1c20", anchor="mm", align="center")
    y += im.height + 110
out.save("card.png")
