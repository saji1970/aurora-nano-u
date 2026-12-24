"""Write the project's own footprints and symbols (parts KiCad's libraries lack).

    python3 makelib.py

Dimensions come from the makers' drawings:
  VL53L5CX   ST DS13754 figures 4 and 32 (solder pattern, view through top)
  AFC01-S24  JUSHUO AFC01-S**FCA-00 recommended PCB pattern
  Touchpad   generated here: 3 rows x 6 columns of diamonds for the
             ESP32-S3's own touch inputs
"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
FP = os.path.join(HERE, "Aurora.pretty")

# ---- touchpad geometry, also used by build.py ----
TP_W, TP_H, ROWS, COLS, GAP = 56.0, 26.0, 3, 6, 0.5
PX, PY = TP_W / COLS, TP_H / ROWS


def diamonds():
    """[(pad number, [(x, y), ...])], origin at the centre of the pad."""
    out = []
    # shrink each diamond so neighbouring edges are GAP apart
    k = 1 - GAP / (2 * (PX / 2) * (PY / 2) / ((PX / 2) ** 2 + (PY / 2) ** 2) ** 0.5)
    hx, hy = PX / 2 * k, PY / 2 * k
    X0, Y0 = -TP_W / 2, -TP_H / 2
    for r in range(ROWS):
        for c in range(COLS + 1):
            x, y = X0 + PX * c, Y0 + PY * (r + 0.5)
            p = [(x, y - hy), (x + hx, y), (x, y + hy), (x - hx, y)]
            if c == 0:
                p = p[:3]
            if c == COLS:
                p = [p[0], p[2], p[3]]
            out.append((r + 1, p))
    for c in range(COLS):
        for r in range(ROWS + 1):
            x, y = X0 + PX * (c + 0.5), Y0 + PY * r
            p = [(x, y - hy), (x + hx, y), (x, y + hy), (x - hx, y)]
            if r == 0:
                p = p[1:]
            if r == ROWS:
                p = [p[0], p[1], p[3]]
            out.append((ROWS + c + 1, p))
    return out


def links():
    """Row links (top copper) and column links (inner copper, two vias each)."""
    X0, Y0 = -TP_W / 2, -TP_H / 2
    rows, cols = [], []
    for r in range(ROWS):
        for c in range(COLS):
            x, y = X0 + PX * (c + 0.5), Y0 + PY * (r + 0.5)
            rows.append((r + 1, (x - 1.4, y), (x + 1.4, y)))
            cols.append((ROWS + c + 1, (x, y - 1.5), (x, y + 1.5)))
    return rows, cols


def head(name, descr, attr="smd"):
    return [f'(footprint "{name}"', '  (version 20240108) (generator "aurora_makelib") (layer "F.Cu")',
            f'  (descr "{descr}") (attr {attr})',
            '  (property "Reference" "REF**" (at 0 -4 0) (layer "F.SilkS") (effects (font (size 1 1) (thickness 0.15))))',
            f'  (property "Value" "{name}" (at 0 4 0) (layer "F.Fab") (effects (font (size 1 1) (thickness 0.15))))']


def rect(layer, x0, y0, x1, y1, w):
    return f'  (fp_rect (start {x0} {y0}) (end {x1} {y1}) (stroke (width {w}) (type solid)) (fill none) (layer "{layer}"))'


def line(layer, x0, y0, x1, y1, w=0.12):
    return f'  (fp_line (start {x0} {y0}) (end {x1} {y1}) (stroke (width {w}) (type solid)) (layer "{layer}"))'


def smd(num, x, y, w, h):
    return f'  (pad "{num}" smd rect (at {x:g} {y:g}) (size {w:g} {h:g}) (layers "F.Cu" "F.Mask" "F.Paste"))'


def write(name, lines):
    os.makedirs(FP, exist_ok=True)
    with open(os.path.join(FP, name + ".kicad_mod"), "w") as fh:
        fh.write("\n".join(lines + [")"]) + "\n")


def vl53l5cx():
    L = head("ST_VL53L5CX", "ST VL53L5CX 8x8 time-of-flight sensor, optical LGA16 6.4x3.0 mm")
    for i in range(7):
        x = 2.25 - 0.75 * i          # column 1 is on the right, seen from the top
        L.append(smd(f"A{i+1}", x, 1.05, 0.5, 0.5))
        L.append(smd(f"C{i+1}", x, -1.05, 0.5, 0.5))
    L += [smd("B1", 2.65, 0, 0.5, 0.5), smd("B7", -2.65, 0, 0.5, 0.5), smd("B4", 0, 0, 2.316, 1.2)]
    L += [rect("F.Fab", -3.2, -1.5, 3.2, 1.5, 0.1), rect("F.CrtYd", -3.45, -1.75, 3.45, 1.75, 0.05),
          line("F.SilkS", -3.35, -1.65, 3.35, -1.65), line("F.SilkS", -3.35, 1.65, 2.7, 1.65),
          '  (fp_circle (center 3.55 1.65) (end 3.7 1.65) (stroke (width 0.15) (type solid)) (fill solid) (layer "F.SilkS"))']
    write("ST_VL53L5CX", L)


def afc01():
    n = 24
    a = 0.5 * (n - 1)
    L = head("Jushuo_AFC01-S24FCA-00_1x24-1MP_P0.50_Horizontal",
             "JUSHUO AFC01-S24FCA-00, 24-pin 0.5 mm FPC, bottom contact, flip lock, cable enters from +y")
    for i in range(n):
        L.append(smd(i + 1, -a / 2 + 0.5 * i, 0, 0.3, 1.3))
    for s in (-1, 1):
        L.append(smd("MP", s * (a / 2 + 1.7), 2.68, 2.0, 1.6))
    hw = 16.4 / 2
    L += [rect("F.Fab", -hw, 0.3, hw, 5.65, 0.1), rect("F.CrtYd", -hw - 0.5, -0.9, hw + 0.5, 6.1, 0.05),
          line("F.SilkS", -hw, 5.75, hw, 5.75), line("F.SilkS", -hw, 4.0, -hw, 5.75), line("F.SilkS", hw, 4.0, hw, 5.75),
          line("F.SilkS", -hw, 0.3, -hw, 1.5), line("F.SilkS", hw, 0.3, hw, 1.5),
          line("F.SilkS", -hw, 0.3, -6.2, 0.3), line("F.SilkS", 6.2, 0.3, hw, 0.3),
          line("F.SilkS", -6.2, 0.3, -6.2, -0.65)]
    write("Jushuo_AFC01-S24FCA-00_1x24-1MP_P0.50_Horizontal", L)


def touchpad():
    L = head("Aurora_Touchpad_56x26_3Rx6C", "Self-capacitance touchpad, 3 rows (pads 1-3) x 6 columns (pads 4-9)",
             "exclude_from_pos_files exclude_from_bom")
    for num, pts in diamonds():
        cx = sum(p[0] for p in pts) / len(pts)
        cy = sum(p[1] for p in pts) / len(pts)
        poly = " ".join(f"(xy {x-cx:.4f} {y-cy:.4f})" for x, y in pts)
        L.append(f'  (pad "{num}" smd custom (at {cx:.4f} {cy:.4f}) (size 1 1) (layers "F.Cu")'
                 f' (options (clearance outline) (anchor circle)) (primitives (gr_poly (pts {poly}) (width 0) (fill yes))))')
    x, y = TP_W / 2 + 0.7, TP_H / 2 + 0.7
    L += [rect("F.SilkS", -x, -y, x, y, 0.2), rect("F.Fab", -x, -y, x, y, 0.1),
          rect("F.CrtYd", -x, -y, x, y, 0.05)]
    write("Aurora_Touchpad_56x26_3Rx6C", L)


def symbol(name, pins, fp):
    """pins: [(number, name, type, side)] with side L or R."""
    left = [p for p in pins if p[3] == "L"]
    right = [p for p in pins if p[3] == "R"]
    h = max(len(left), len(right)) * 2.54
    e = "(effects (font (size 1.27 1.27)))"
    eh = "(effects (font (size 1.27 1.27)) (hide yes))"
    o = [f'  (symbol "{name}"', "    (exclude_from_sim no) (in_bom yes) (on_board yes)",
         f'    (property "Reference" "U" (at 0 {h/2+2.54} 0) {e})', f'    (property "Value" "{name}" (at 0 {-h/2-2.54} 0) {e})',
         f'    (property "Footprint" "{fp}" (at 0 0 0) {eh})', f'    (property "Datasheet" "" (at 0 0 0) {eh})',
         f'    (symbol "{name}_0_1"', f"      (rectangle (start -10.16 {h/2+1.27:.2f}) (end 10.16 {-h/2-1.27:.2f}) (stroke (width 0.254) (type default)) (fill (type background)))", "    )",
         f'    (symbol "{name}_1_1"']
    top = round((h / 2 - 1.27) / 1.27) * 1.27
    for side, lst in (("L", left), ("R", right)):
        for i, (num, nm, typ, _s) in enumerate(lst):
            x, ang = (-12.7, 0) if side == "L" else (12.7, 180)
            o.append(f'      (pin {typ} line (at {x} {top - 2.54*i:.2f} {ang}) (length 2.54) (name "{nm}" {e}) (number "{num}" {e}))')
    o += ["    )", "  )"]
    return "\n".join(o)


def symbols():
    path = os.path.join(HERE, "symbols", "Aurora.kicad_sym")
    # the Aurora-Nano-U symbol is the one the daughter board uses
    src = open(os.path.join(HERE, "..", "nano-u-daughter", "symbols", "Aurora.kicad_sym")).read().rstrip()
    src = src[:-1].rstrip()
    tof = [("A4", "IOVDD", "power_in", "L"), ("B1", "AVDD", "power_in", "L"), ("B7", "AVDD", "power_in", "L"),
           ("C3", "SDA", "bidirectional", "L"), ("C4", "SCL", "input", "L"), ("A3", "INT", "open_collector", "L"),
           ("A5", "LPn", "input", "L"), ("A1", "I2C_RST", "input", "L"), ("C2", "RSVD6", "passive", "L"),
           ("A2", "RSVD4", "passive", "R"), ("A6", "RSVD1", "passive", "R"), ("A7", "RSVD2", "passive", "R"),
           ("C6", "RSVD3", "passive", "R"), ("C5", "RSVD5", "no_connect", "R"), ("C1", "GND", "power_in", "R"),
           ("C7", "GND", "passive", "R"), ("B4", "THERMAL", "passive", "R")]
    sw = [("5", "IN", "power_in", "L"), ("4", "EN", "input", "L"), ("3", "ISET", "passive", "L"),
          ("1", "OUT", "power_out", "R"), ("2", "GND", "power_in", "R")]
    body = "\n".join([symbol("VL53L5CX", tof, "Aurora:ST_VL53L5CX"),
                      symbol("SY6280AAC", sw, "Package_TO_SOT_SMD:SOT-23-5")])
    with open(path, "w") as fh:
        fh.write(src + "\n" + body + "\n)\n")


if __name__ == "__main__":
    vl53l5cx(); afc01(); touchpad(); symbols()
    print("wrote Aurora.pretty and symbols/Aurora.kicad_sym")
