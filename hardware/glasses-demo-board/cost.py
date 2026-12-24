"""What the board costs: parts per board and JLCPCB's published assembly fees.

    python3 cost.py [boards made] [boards assembled]

Part prices are LCSC's, USD, small quantity, read on 2026-12-24. Assembly fees
are from jlcpcb.com/help/article/pcb-assembly-price (updated 2026-10-22).
The bare-board price and shipping are estimates; the order page has the real one.
"""
import sys
import design as D

PRICE = {  # LCSC number: USD each
    "C2913202": 5.47, "C262669": 0.122, "C88360": 0.45, "C165948": 0.19, "C318884": 0.02, "C7519": 0.16,
    "C6186": 0.20, "C51118": 0.17, "C53099": 0.066, "C460310": 0.24, "C55136": 0.087, "C201653": 0.95,
    "C465732": 0.69, "C5267406": 2.87, "C3178303": 7.26, "C5187527": 0.63, "C9002": 0.095, "C124375": 0.028,
    "C124376": 0.035, "C492423": 0.078, "C2286": 0.008,
}
PASSIVE = 0.01          # resistors and capacitors, rounded up
BASIC = {"C1525", "C52923", "C15525", "C19666", "C45783", "C25105", "C25117", "C11702", "C25879", "C25900",
         "C25905", "C25744", "C25792", "C2286", "C6186"}   # no feeder fee; check on the order page
THROUGH_HOLE = 2 * 6 + 3 + 12          # header pins, soldered by hand
JOINTS = sum(len(p["pins"]) for p in D.PARTS if p["in_bom"] and not p["dnp"])
XRAY = {"U4", "U12", "U14"}            # joints hidden under the part

made = int(sys.argv[1]) if len(sys.argv) > 1 else 5
built = int(sys.argv[2]) if len(sys.argv) > 2 else 2
fitted = [D.LCSC[p["ref"]] for p in D.PARTS if p["in_bom"] and not p["dnp"]]
parts = sum(PRICE.get(c, PASSIVE) for c in fitted)
extended = len(set(fitted) - BASIC)

fees = 8.18 + 1.53 + 3.07 * extended + 3.58 + 0.45
per_order = built * (JOINTS * 0.0016 + THROUGH_HOLE * 0.0164 + len(XRAY) * 1.64)
bare, ship = 10.0, 20.0
print(f"parts for one board           ${parts:7.2f}   ({len(fitted)} parts)")
print(f"{made} bare boards (estimate)     ${bare:7.2f}")
print(f"set-up and {extended} feeder fees     ${fees:7.2f}")
print(f"soldering and X-ray, {built} boards ${per_order:7.2f}")
print(f"shipping (estimate)           ${ship:7.2f}")
print(f"{made} boards, {built} of them assembled ${bare + fees + per_order + built * parts + ship:7.2f}   before tax and duty")
