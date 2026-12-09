#!/usr/bin/env python3
"""Draw the Aurora-Nano-U bonding plan (die pads -> QFN package pins).

Usage: bonding_plan.py ihp|scl out_prefix [layout.png]

Writes out_prefix.svg and out_prefix.png. The pad order is the one the
OpenROAD pad ring uses (config.mk IO_*_PINS); QFN pins are numbered
counter-clockwise from pin 1 at the top of the left side, viewed from the top.
"""
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle, Circle

# Pad order per side, in the direction the package pins count
# (left: top->bottom, bottom: left->right, right: bottom->top, top: right->left).
SIDES = {
    "left":   ["busy", "IOVSS", "IOVDD", "irq_done"],
    "bottom": ["clk", "VDD", "VSS", "rst_n"],
    "right":  ["spi_mosi", "IOVDD", "IOVSS", "spi_miso"],
    "top":    ["spi_cs_n", "VSS", "VDD", "spi_sck"],
}
ORDER = ["left", "bottom", "right", "top"]

ROUTES = {
    "ihp": dict(title="Aurora-Nano-U, IHP SG13G2: 2.0 x 2.0 mm die in QFN-24",
                die=2.0, pkg_pins=24, nc_ends=True, pkg=4.0),
    "scl": dict(title="Aurora-Nano-U, SCL 180 nm: 3.0 x 3.0 mm die in QFN-16 (7 x 7 mm)",
                die=3.0, pkg_pins=16, nc_ends=False, pkg=7.0),
}
# die pad centres along each side, as a fraction of the die edge (from the IHP
# floorplan: 567, 854, 1141, 1428 um on a 2000 um die)
PAD_FRAC = [0.2835, 0.427, 0.5705, 0.714]

COLORS = {"VDD": "#c0392b", "VSS": "#2c3e50", "IOVDD": "#e67e22", "IOVSS": "#7f8c8d"}


def pin_table(route):
    r = ROUTES[route]
    per_side = r["pkg_pins"] // 4
    rows = []
    n = 1
    for side in ORDER:
        names = SIDES[side]
        if r["nc_ends"]:
            names = ["NC"] + names + ["NC"]
        for nm in names:
            rows.append((n, side, nm))
            n += 1
    assert len(rows) == r["pkg_pins"] and all(len(SIDES[s]) + (2 if r["nc_ends"] else 0) == per_side for s in SIDES)
    return rows


def side_xy(side, t, half):
    """point on a square of half-size `half` centred at 0; t in 0..1 along the counting direction"""
    if side == "left":
        return -half, half - 2 * half * t
    if side == "bottom":
        return -half + 2 * half * t, -half
    if side == "right":
        return half, -half + 2 * half * t
    return half - 2 * half * t, half


def draw(route, prefix, layout_png=None):
    r = ROUTES[route]
    rows = pin_table(route)
    per_side = r["pkg_pins"] // 4
    fig, ax = plt.subplots(figsize=(9, 9.6))
    ax.set_aspect("equal")
    ax.axis("off")
    P = 5.0          # package half size, drawing units
    D = 1.9          # die half size, drawing units
    ax.add_patch(Rectangle((-P, -P), 2 * P, 2 * P, fc="#f4f4f4", ec="black", lw=1.5))
    ax.add_patch(Rectangle((-2.8, -2.8), 5.6, 5.6, fc="#dcdcdc", ec="#999", lw=0.8))  # exposed paddle
    if layout_png:
        img = plt.imread(layout_png)
        ax.imshow(img, extent=(-D, D, -D, D), zorder=2)
    else:
        ax.add_patch(Rectangle((-D, -D), 2 * D, 2 * D, fc="#b8c7d9", ec="black", lw=1, zorder=2))
    ax.add_patch(Rectangle((-D, -D), 2 * D, 2 * D, fill=False, ec="black", lw=1.2, zorder=3))
    # pin-1 marks
    ax.add_patch(Circle((-P + 0.35, P - 0.35), 0.12, color="black"))
    ax.add_patch(Circle((-D + 0.15, D - 0.15), 0.06, color="yellow", zorder=4))

    for side in ORDER:
        pins = [row for row in rows if row[1] == side]
        for k, (num, _, name) in enumerate(pins):
            t = (k + 0.5) / per_side
            px, py = side_xy(side, 0.12 + 0.76 * t, P - 0.45)
            lx, ly = side_xy(side, 0.12 + 0.76 * t, P + 0.25)
            w = 0.55 if side in ("left", "right") else 0.3
            h = 0.3 if side in ("left", "right") else 0.55
            ax.add_patch(Rectangle((px - w / 2, py - h / 2), w, h, fc="#c9a227", ec="black", lw=0.6))
            rot = 0 if side in ("left", "right") else 90
            ha = {"left": "right", "right": "left"}.get(side, "center")
            va = {"bottom": "top", "top": "bottom"}.get(side, "center")
            ax.text(lx, ly, f"{num} {name}", rotation=rot, ha=ha, va=va, fontsize=8.5,
                    color=COLORS.get(name, "black"), fontweight="bold" if name != "NC" else "normal")
            if name == "NC":
                continue
            j = SIDES[side].index(name)
            dx, dy = side_xy(side, PAD_FRAC[j], D - 0.08)
            ax.add_patch(Rectangle((dx - 0.07, dy - 0.07), 0.14, 0.14, fc="#f1c40f", ec="black", lw=0.5, zorder=5))
            ax.plot([dx, px], [dy, py], color=COLORS.get(name, "#8e44ad"), lw=1.0, zorder=4)
    ax.set_xlim(-P - 1.6, P + 1.6)
    ax.set_ylim(-P - 1.6, P + 1.6)
    ax.set_title(r["title"] + "\nTop view. Pin 1 at the black dot; die corner marked yellow = pin-1 side.",
                 fontsize=10)
    fig.savefig(prefix + ".svg", bbox_inches="tight")
    fig.savefig(prefix + ".png", dpi=200, bbox_inches="tight")
    with open(prefix + ".csv", "w") as f:
        f.write("package_pin,side,signal\n")
        for num, side, name in rows:
            f.write(f"{num},{side},{name}\n")


if __name__ == "__main__":
    draw(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None)
