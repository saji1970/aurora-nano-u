"""Write JLCPCB-style BOM and CPL files from design.py and KiCad's placement file.

    python3 jlc.py      (run by `make fab`, after fab/*_pos.csv is written)

The Nano-U chip (U13), its clock (Y2) and that clock's capacitor are marked
do-not-place: they are fitted by hand if a bare chip arrives.
"""
import csv
import os
import sys
from collections import OrderedDict

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import design as D  # noqa: E402

FAB = os.path.join(HERE, "fab")
assembled = [p for p in D.PARTS if p.get("in_bom", True) and not p.get("dnp")]


def ref_key(r):
    head = r.rstrip("0123456789")
    return head, int(r[len(head):] or 0)


groups = OrderedDict()
for p in assembled:
    key = (p["value"], p["footprint"].split(":")[1], p["mpn"], D.LCSC.get(p["ref"], ""))
    groups.setdefault(key, []).append(p["ref"])

with open(os.path.join(FAB, D.PROJECT + "_BOM_JLCPCB.csv"), "w", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["Comment", "Designator", "Footprint", "Manufacturer Part", "LCSC Part #", "Quantity"])
    for (value, fp, mpn, lcsc), refs in groups.items():
        refs.sort(key=ref_key)
        w.writerow([value, ",".join(refs), fp, mpn, lcsc, len(refs)])

keep = {p["ref"] for p in assembled}
with open(os.path.join(FAB, D.PROJECT + "_pos.csv")) as fh, \
        open(os.path.join(FAB, D.PROJECT + "_CPL_JLCPCB.csv"), "w", newline="") as out:
    w = csv.writer(out)
    w.writerow(["Designator", "Mid X", "Mid Y", "Layer", "Rotation"])
    for row in csv.DictReader(fh):
        if row["Ref"] in keep:
            w.writerow([row["Ref"], row["PosX"] + "mm", row["PosY"] + "mm",
                        "Top" if row["Side"] == "top" else "Bottom", row["Rot"]])
print("wrote JLCPCB BOM and CPL to", FAB)
