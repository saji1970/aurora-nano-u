"""Crop the KiCad board renders to the board outline, for use as textures in the POC assembly render."""
import os
import sys
from PIL import Image

HW = os.path.join(os.path.dirname(__file__), "..", "..", "hardware")
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "..", "hardware", "glasses-frame", "render", "tex")
SRC = {
    "io_carrier": ("io-carrier/fab/render_top.png", None),
    "nano_u": ("nano-u-daughter/fab/render_top.png", None),   # chip pads empty: the chip is hand-fitted later
    "touchpad": ("temple-touchpad/fab/render_bottom.png", None),
}


def board_bbox(im):
    """Bounding box of the non-background pixels (background is near white)."""
    g = im.convert("L").point(lambda v: 255 if v < 200 else 0)
    return g.getbbox()


os.makedirs(OUT, exist_ok=True)
for name, (path, box) in SRC.items():
    src = Image.open(os.path.join(HW, path)).convert("RGBA")
    im = Image.new("RGB", src.size, (255, 255, 255))
    im.paste(src, mask=src.getchannel("A"))
    if box:
        im = im.crop(box)
    im = im.crop(board_bbox(im))
    im.save(os.path.join(OUT, name + ".png"))
    print(name, im.size)
