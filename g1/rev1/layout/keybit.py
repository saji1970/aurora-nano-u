#!/usr/bin/env python3
"""keybit.py PLATFORM OUTDIR: the cell aurora_keybit for rtl/g1r1_key.sv, as LEF, GDS and LIB.

It is IHP's sg13g2_tiehi and, mirrored beside it, sg13g2_tielo, with one piece of Metal2 over both
outputs. Which of the two is joined to it is decided by contacts (Via1) that this cell does not have:
layout/key.py adds them to the finished layout. Nothing else changes with the key, so the layout,
its wires and its timing are the same for every key. The timing library says nothing about the value,
so no tool can build on it."""
import os, re, sys
import klayout.db as d
plat, out = (sys.argv + ["", ""])[1:3]
W, H = 3.84, 3.78
M1, V1, M2, M2PIN, M2TEXT = (8, 0), (19, 0), (10, 0), (10, 2), (10, 25)
Q = [(1.3, 1.5, 1.585, 2.91), (2.255, 0.485, 2.54, 1.8), (1.3, 1.5, 2.54, 1.8)]
CONTACTS = {1: [(1.345, 2.25), (1.345, 2.66)], 0: [(2.305, 0.545), (2.305, 0.955)]}      # lower left corners, 0.19 wide

def cell(ly):
    """draws the cell into a layout that has IHP's cells"""
    c = ly.create_cell("aurora_keybit")
    c.insert(d.DCellInstArray(ly.cell("sg13g2_tiehi").cell_index(), d.DTrans()))
    c.insert(d.DCellInstArray(ly.cell("sg13g2_tielo").cell_index(), d.DTrans(d.DTrans.M90, d.DVector(W, 0))))
    poly = d.Region([d.DBox(*q).to_itype(ly.dbu) for q in Q]).merged()
    c.shapes(ly.layer(*M2)).insert(poly); c.shapes(ly.layer(*M2PIN)).insert(poly)
    c.flatten(-1, True)       # one cell without cells inside, for layout/lvs.py
    c.shapes(ly.layer(*M2TEXT)).insert(d.DText("Q", d.DTrans(d.DVector(1.44, 2.6))))
    return c

def main():
    os.makedirs(out, exist_ok=True)
    ly = d.Layout(); ly.read(f"{plat}/gds/sg13g2_stdcell.gds")
    c = cell(ly)
    o = d.SaveLayoutOptions(); o.select_cell(c.cell_index()); o.format = "GDS2"
    ly.write(f"{out}/aurora_keybit.gds", o)
    # LEF: IHP's shapes of both halves
    lef = open(f"{plat}/lef/sg13g2_stdcell.lef").read()
    def rects(name, part):
        m = re.search(rf"^MACRO {name}\n(.*?)^END {name}$", lef, re.S | re.M)[1]
        body = re.search(rf"^  PIN {part}\n(.*?)^  END {part}$" if part != "OBS" else r"^  OBS\n(.*?)^  END$", m, re.S | re.M)[1]
        assert set(re.findall(r"LAYER (\w+) ;", re.sub(r"ANTENNA.*", "", body))) == {"Metal1"}
        return [tuple(map(float, r)) for r in re.findall(r"RECT ([\d.-]+) ([\d.-]+) ([\d.-]+) ([\d.-]+) ;", body)]
    def both(part, l="", r=""):
        a = rects("sg13g2_tiehi", l or part); b = rects("sg13g2_tielo", r or part)
        return "".join(f"        RECT {x0:g} {y0:g} {x1:g} {y1:g} ;\n" for x0, y0, x1, y1 in a + [(W - x1, y0, W - x0, y1) for x0, y0, x1, y1 in b])
    with open(f"{out}/aurora_keybit.lef", "w") as f:
        f.write(f"""VERSION 5.7 ;
BUSBITCHARS "[]" ;
DIVIDERCHAR "/" ;
MACRO aurora_keybit
  CLASS CORE ;
  ORIGIN 0 0 ;
  FOREIGN aurora_keybit 0 0 ;
  SIZE {W} BY {H} ;
  SYMMETRY X Y ;
  SITE CoreSite ;
""")
        for p, use in (("VDD", "POWER"), ("VSS", "GROUND")):
            f.write(f"  PIN {p}\n    DIRECTION INOUT ;\n    USE {use} ;\n    SHAPE ABUTMENT ;\n    PORT\n      LAYER Metal1 ;\n{both(p)}    END\n  END {p}\n")
        f.write("  PIN Q\n    DIRECTION OUTPUT ;\n    USE SIGNAL ;\n    ANTENNADIFFAREA 0.2992 LAYER Metal2 ;\n    PORT\n      LAYER Metal2 ;\n"
                + "".join("        RECT %g %g %g %g ;\n" % q for q in Q) + "    END\n  END Q\n")
        f.write(f"  OBS\n    LAYER Metal1 ;\n{both('OBS')}{both('', 'L_HI', 'L_LO')}  END\nEND aurora_keybit\nEND LIBRARY\n")
    # LIB: the strength of a tie cell, without a value
    for corner in ("typ_1p20V_25C", "slow_1p08V_125C", "fast_1p32V_m40C"):
        s = open(f"{plat}/lib/sg13g2_stdcell_{corner}.lib").read()
        head = s[:s.index("  cell (")]; head = re.sub(r"library \(\S+\)", f"library (aurora_keybit_{corner})", head, count=1)
        cap = re.search(r"cell \(sg13g2_tielo\).*?max_capacitance : ([\d.]+);", s, re.S)[1]
        leak = sum(float(re.search(rf"cell \({n}\).*?cell_leakage_power : ([\d.]+);", s, re.S)[1]) for n in ("sg13g2_tiehi", "sg13g2_tielo"))
        open(f"{out}/aurora_keybit_{corner}.lib", "w").write(head + f"""  cell (aurora_keybit) {{
    area : {W * H:.4f};
    dont_touch : true;
    dont_use : true;
    cell_leakage_power : {leak:.4f};
    pg_pin (VDD) {{ pg_type : "primary_power"; voltage_name : "VDD"; }}
    pg_pin (VSS) {{ pg_type : "primary_ground"; voltage_name : "VSS"; }}
    pin (Q) {{ direction : "output"; max_capacitance : {cap}; related_power_pin : "VDD"; related_ground_pin : "VSS"; }}
  }}
}}
""")
if __name__ == "__main__": main()
