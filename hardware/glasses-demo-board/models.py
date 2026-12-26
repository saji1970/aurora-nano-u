"""Simple 3D shapes for the parts KiCad's library has no model of (pictures only).

    pip install cadquery && python3 models.py      writes Aurora.3dshapes/*.step
"""
import os
import cadquery as cq

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "Aurora.3dshapes")
METAL, BLACK, WHITE, GOLD = (cq.Color(*c) for c in ((.75, .76, .78), (.09, .09, .1), (.85, .85, .82), (.8, .65, .3)))


def box(x0, y0, z0, x1, y1, z1):
    return cq.Workplane().box(x1 - x0, y1 - y0, z1 - z0, centered=False).translate((x0, y0, z0))


def save(name, *solids):
    a = cq.Assembly()
    for shape, colour in solids:
        a.add(shape, color=colour)
    a.export(os.path.join(OUT, name + ".step"))


os.makedirs(OUT, exist_ok=True)
shell = box(-4.47, -3.65, 0, 4.47, 3.65, 3.2).edges("|Y").fillet(1.3)
mouth = box(-4.1, -3.7, .35, 4.1, 2.5, 2.85).edges("|Y").fillet(1.1)
save("USB_C", (shell.cut(mouth), METAL), (box(-3.3, -2.9, 1.25, 3.3, 3.0, 1.95), BLACK))
save("Button", (box(-2.55, -2.55, 0, 2.55, 2.55, 1.0), METAL), (cq.Workplane().circle(1.25).extrude(1.5), BLACK))
save("QFN24", (box(-2, -2, .02, 2, 2, .8), BLACK), (cq.Workplane(origin=(-1.4, 1.4, .8)).circle(.2).extrude(.01), WHITE))
save("Camera_connector", (box(-8.2, -3.9, 0, 8.2, -.4, 1.6), WHITE), (box(-8.0, -5.6, .3, 8.0, -3.9, 1.7), BLACK))
save("VL53L5CX", (box(-3.2, -1.5, 0, 3.2, 1.5, 1.4), BLACK), (box(-2.4, -.6, 1.4, -1.2, .6, 1.42), GOLD),
     (box(.8, -.6, 1.4, 2.4, .6, 1.42), GOLD))
save("Clock", (box(-1.25, -1, 0, 1.25, 1, .75), METAL))
