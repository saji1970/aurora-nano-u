"""Planes, design rules and tracks.

    ./run.sh python3 route.py export      planes + rules, writes route/board.dsn for Freerouting
    ./run.sh python3 route.py pads        planes + rules, writes route/copper.txt for weave.cpp (boards with laser holes)
    ./run.sh python3 route.py import      reads route/board.ses, cleans up, writes route/copper.txt for close.cpp
    ./run.sh python3 route.py finish      reads route/closed.txt, widens the supplies, fills the planes, saves the board

route.sh runs the whole chain. Ten layers: 1 parts and signals, 2 ground, 3 and 4 signals, 5 +1V8, 6 battery with a +1V2
island under the chip, 7 and 8 signals, 9 ground, 10 parts and signals. LAYERS=8 leaves about 30 connections open.
"""
import json
import os
import re
import sys
import pcbnew
sys.path.insert(0, os.getcwd())                       # parts.py and circuit.py come from the folder this is run in
import circuit as C                                   # noqa: E402
from parts import BOARD, NOTCH, NAME, CORE, POURS, HOLE_GAP, MICRO     # noqa: E402

mm = pcbnew.FromMM
OFF = 50.0
PCB = NAME + ".kicad_pcb"
bw, bh, _ = BOARD
TRACK, GAP, WIDE = 0.09, 0.09, 0.09
VIA, DRILL = 0.25, float(os.environ.get("DRILL", "0.1"))
KEEP = round(DRILL + 2 * (HOLE_GAP - GAP), 2)   # the router only knows pad sizes, so it sees a via wide enough for that
EDGE = 0.25
LAYERS = int(os.environ.get("LAYERS", "10"))
# plane layers by copper layer number: ground, ground, +1V8, battery and +1V2
GND1, GND2, RAIL, BATT = {8: ("In1.Cu", "In6.Cu", "In3.Cu", "In4.Cu"), 10: ("In1.Cu", "In8.Cu", "In4.Cu", "In5.Cu"), 12: ("In1.Cu", "In10.Cu", "In4.Cu", "In7.Cu")}[LAYERS]

# With MICRO there is no via through the whole board, and weave.cpp routes instead of Freerouting. Laser holes join layers 1-2 and 9-10, buried holes join 2 to 9, so
# parts on the two faces no longer block each other. The outer inside layers then carry signals and the grounds move in.
if MICRO:
    GND1, GND2, RAIL, BATT = "In2.Cu", "In7.Cu", "In4.Cu", "In5.Cu"


def write_project(via=VIA):
    json.dump({
        "board": {"design_settings": {"rules": {
            "min_clearance": GAP, "min_track_width": TRACK, "min_via_diameter": VIA, "min_through_hole_diameter": DRILL,
            "min_copper_edge_clearance": EDGE, "min_hole_clearance": HOLE_GAP, "min_hole_to_hole": 0.2, "min_via_annular_width": 0.05}}},
        "meta": {"filename": NAME + ".kicad_pro", "version": 3},
        "net_settings": {"meta": {"version": 4}, "classes": [
            {"name": "Default", "clearance": GAP, "track_width": TRACK, "via_diameter": via, "via_drill": DRILL, "priority": 2147483647}]},
    }, open(NAME + ".kicad_pro", "w"), indent=1)


def outline(g):
    """The board edge pulled in by g, around the USB-C notch."""
    if not NOTCH:
        return [(g, g), (bw - g, g), (bw - g, bh - g), (g, bh - g)]
    (x0, x1, y, _), = NOTCH.values()
    return [(g, g), (bw - g, g), (bw - g, bh - g), (x1 + g, bh - g), (x1 + g, y - g), (x0 - g, y - g), (x0 - g, bh - g), (g, bh - g)]


def around_core(g):
    """The battery plane: the whole layer except the island, as one outline with a 0.2 mm slit at the bottom."""
    x0, y0, x1, y1 = CORE[0] - g, CORE[1] - g, CORE[2] + g, CORE[3] + g
    m = 12.7
    o = outline(EDGE + 0.05)                          # starts top left, clockwise, ends bottom left
    low = o[-1][1]
    return [(m - 0.1, low), o[-1], *o[:-1], (m + 0.1, low), (m + 0.1, y1), (x1, y1), (x1, y0), (x0, y0), (x0, y1), (m - 0.1, y1)]


def zone(board, net, layer, pts):
    z = pcbnew.ZONE(board)
    z.SetLayer(layer)
    z.SetNet(board.FindNet(net))
    p = z.Outline()
    p.NewOutline()
    for x, y in pts:
        p.Append(mm(OFF + x), mm(OFF + y))
    z.SetLocalClearance(mm(0.12))
    z.SetMinThickness(mm(0.1))
    z.SetPadConnection(pcbnew.ZONE_CONNECTION_FULL)
    z.SetIslandRemovalMode(pcbnew.ISLAND_REMOVAL_MODE_ALWAYS)
    board.Add(z)
    return z


def add_planes(board):
    full = outline(EDGE + 0.05)
    cu = board.GetLayerID
    zone(board, "GND", cu(GND1), full)
    zone(board, "GND", cu(GND2), full)
    zone(board, "+1V8", cu(RAIL), full)
    if not CORE:                                      # no battery on this board: the whole layer is +1V2
        zone(board, "+1V2", cu(BATT), full)
        return
    x0, y0, x1, y1 = CORE
    zone(board, "+1V2", cu(BATT), [(x0, y0), (x1, y0), (x1, y1), (x0, y1)])
    zone(board, "VBAT", cu(BATT), full)          # drawn whole; the island has priority when the planes are filled
    zs = [z for z in board.Zones() if z.GetLayer() == cu(BATT)]
    for z in zs:
        z.SetAssignedPriority(1 if z.GetNetname() == "+1V2" else 0)


def reach(conn, start, kind=None):
    """Ids of everything joined to an item. With a kind: whether anything of that kind is joined to it."""
    seen, todo = set(), [start]
    while todo:
        item = todo.pop()
        if kind is not None and item.Type() == kind:
            return True
        if item.m_Uuid.AsString() not in seen:
            seen.add(item.m_Uuid.AsString())
            todo += list(conn.GetConnectedItems(item))
    return False if kind is not None else seen


def signal_layers(board):
    planes = {board.GetLayerID(n) for n in (GND1, GND2, RAIL, BATT)}
    return [la for la in board.GetEnabledLayers().CuStack() if la not in planes]


def write_copper(board):
    """Everything close.cpp needs to know, in board millimetres."""
    board.BuildConnectivity()
    conn = board.GetConnectivity()
    layers = signal_layers(board)
    pads = {}
    for p in board.GetPads():
        if p.GetNetCode() > 0:
            pads.setdefault(p.GetNetname(), []).append(p)
    names = [""] + sorted(pads)
    fixed = {"", *C.FIXED}
    (x0, x1, y, _), = NOTCH.values() or [(-9, -9, 99, 0)]
    out = ["board %s %s %s %s %s %s %s %s %s %s %s %d" % (bw, bh, x0, x1, y, EDGE, TRACK, GAP, VIA, DRILL, HOLE_GAP, len(layers))]
    broken = []
    for n in names:
        seen = reach(conn, pads[n][0]) if n not in fixed else ()
        is_open = n not in fixed and any(p.m_Uuid.AsString() not in seen for p in pads[n])
        broken += [n] * is_open
        out.append("net %s %d %d" % (n or "-", n in fixed, is_open))
    where = lambda item: sum(1 << i for i, la in enumerate(layers) if item.IsOnLayer(la))
    um = lambda v: v / 1e6 - OFF
    for p in board.GetPads():
        if not where(p) and not drill_of(p):
            continue
        b = p.GetBoundingBox()
        r = b.GetWidth() / 2e6 if p.GetShape() == pcbnew.PAD_SHAPE_CIRCLE else 0
        out.append("P %d %d %.6f %.6f %.6f %.6f %.6f %.6f" % (names.index(p.GetNetname()), where(p) or (1 << len(layers)) - 1, um(b.GetLeft()), um(b.GetTop()), um(b.GetRight()), um(b.GetBottom()), r, drill_of(p) / 1e6))
    for t in board.GetTracks():
        a, e = t.GetStart(), t.GetEnd()
        kind = "V" if t.Type() == pcbnew.PCB_VIA_T else "T"
        out.append("%s %d %d %.6f %.6f %.6f %.6f %.6f %.6f" % (kind, names.index(t.GetNetname()), where(t), um(a.x), um(a.y), um(e.x), um(e.y), (VIA if kind == "V" else t.GetWidth() / 1e6), DRILL if kind == "V" else 0))
    open("route/copper.txt", "w").write("\n".join(out) + "\n")
    print("open signals:", broken)


def read_closed(board):
    """Put the tracks from close.cpp on the board."""
    layers = signal_layers(board)
    for line in open("route/closed.txt"):
        k, net, *v = line.split()
        if k == "net":
            for t in [t for t in board.GetTracks() if t.GetNetname() == net]:
                board.Delete(t)
            continue
        at = [pcbnew.VECTOR2I(mm(OFF + float(v[i])), mm(OFF + float(v[i + 1]))) for i in (1, 3)]
        if k == "V":
            t = pcbnew.PCB_VIA(board)
            t.SetPosition(at[0])
            t.SetWidth(mm(VIA))
            t.SetDrill(mm(DRILL))
            if MICRO:
                ends = [layers[i] for i in range(len(layers)) if int(v[0]) >> i & 1]
                laser = len(ends) == 2
                t.SetViaType(pcbnew.VIATYPE_MICROVIA if laser else pcbnew.VIATYPE_BURIED)
                t.SetLayerPair(ends[0], ends[-1])
                t.SetWidth(mm(0.25 if laser else 0.35))
                t.SetDrill(mm(0.1 if laser else 0.15))
        else:
            if at[0] == at[1]:
                continue
            t = pcbnew.PCB_TRACK(board)
            t.SetStart(at[0])
            t.SetEnd(at[1])
            t.SetWidth(mm(TRACK))
            t.SetLayer(layers[int(v[0]).bit_length() - 1])
        t.SetNet(board.FindNet(net))
        board.Add(t)


# A laser hole is held in the middle of its pad, so what counts is the pad's distance to other copper, not the hole's.
LASER_RULE = """(version 1)
(rule "laser holes" (condition "A.Type == 'Via' && A.Via_Type == 'Micro'") (constraint hole_clearance (min 0.16mm)))
"""


def pads():
    """For weave.cpp: planes, rules and the bare pads."""
    os.makedirs("route", exist_ok=True)
    write_project()
    board = pcbnew.LoadBoard(PCB)
    board.SetCopperLayerCount(LAYERS)
    add_planes(board)
    board.Save(PCB)
    write_copper(board)
    open(NAME + ".kicad_dru", "w").write(LASER_RULE)


def export():
    os.makedirs("route", exist_ok=True)
    write_project(KEEP)
    board = pcbnew.LoadBoard(PCB)
    board.SetCopperLayerCount(LAYERS)
    add_planes(board)
    pcbnew.ZONE_FILLER(board).Fill(board.Zones())
    board.Save(PCB)
    dsn = "route/board.dsn"
    assert pcbnew.ExportSpecctraDSN(board, dsn)
    text = open(dsn).read()
    for la in (GND1, GND2, RAIL, BATT):
        text = re.sub(r"\(layer %s\n(\s*)\(type signal\)" % re.escape(la), r"(layer %s\n\1(type power)" % la, text)
    # The router does not know zone priorities: draw the battery plane around the +1V2 island.
    if CORE:
        pts = around_core(0.15)
        ring = " ".join("%.0f %.0f" % ((OFF + x) * 1000, -(OFF + y) * 1000) for x, y in pts + pts[:1])
        text, n = re.subn(r"\(plane VBAT \(polygon %s.*?\)\)" % re.escape(BATT), "(plane VBAT (polygon %s 0 %s))" % (BATT, ring), text, flags=re.S)
        assert n == 1
    via = re.search(r'"?(Via\[0-\d+\]_\d+:\d+_um)"?', text).group(1)
    # tracks and vias stay clear of the board edge
    e = outline(EDGE)
    text = re.sub(r"\(path pcb 0 .*?\)", "(path pcb 0 %s)" % " ".join("%.0f %.0f" % ((OFF + x) * 1000, -(OFF + y) * 1000) for x, y in e + e[:1]), text, count=1, flags=re.S)
    # keep vias out of the solder pads
    keep = ""
    for fp in board.GetFootprints():
        for p in fp.Pads():
            if p.GetAttribute() != pcbnew.PAD_ATTRIB_SMD:
                continue
            b = p.GetBoundingBox()
            if min(b.GetWidth(), b.GetHeight()) > mm(1.2):
                continue                              # big ground pads may have vias in them
            x0, y0, x1, y1 = (v / 1000 for v in (b.GetLeft(), b.GetTop(), b.GetRight(), b.GetBottom()))
            la = "B.Cu" if fp.IsFlipped() else "F.Cu"
            keep += '    (via_keepout "%s_%s" (polygon %s 0 %.0f %.0f %.0f %.0f %.0f %.0f %.0f %.0f %.0f %.0f))\n' % (
                fp.GetReference(), p.GetNumber(), la, x0, -y0, x1, -y0, x1, -y1, x0, -y1, x0, -y0)
    k = text.index("    (via ", text.index("(structure"))
    text = text[:k] + keep + text[k:]
    # two classes: rails wide, the rest thin
    head = text[:text.index("    (class ", text.index("(network"))]
    tail = text[text.index("  (wiring"):]
    names = sorted({n for n in re.findall(r'\(net ("[^"]*"|[^\s()]+)', head)})
    big = [n for n in names if n.strip('"') in C.POWER]
    rest = [n for n in names if n not in big]
    for cls, members, w in (("Rails", big, WIDE), ("Default", rest, TRACK)):
        head += '    (class %s %s\n      (circuit (use_via "%s"))\n      (rule (width %.0f) (clearance %.0f)))\n' % (cls, " ".join(members), via, w * 1000, GAP * 1000)
    text = head + "  )\n" + tail
    open(dsn, "w").write(text)
    print("nets to route:", len(names), "rails:", len(big), "via", via)


class Neighbours:
    """What copper is near a spot, so tracks can be widened and vias added without breaking a rule."""

    def __init__(self, board):
        self.cells = {}
        for t in board.GetTracks():
            self.add(t)
        for p in board.GetPads():
            self.add(p)

    def add(self, item):
        b = item.GetBoundingBox()
        for i in range(b.GetLeft() // 1000000, b.GetRight() // 1000000 + 1):
            for j in range(b.GetTop() // 1000000, b.GetBottom() // 1000000 + 1):
                self.cells.setdefault((i, j), []).append(item)

    def near(self, x0, y0, x1, y1):
        found = {}
        for i in range(int(x0 // 1000000) - 1, int(x1 // 1000000) + 2):
            for j in range(int(y0 // 1000000) - 1, int(y1 // 1000000) + 2):
                for item in self.cells.get((i, j), []):
                    found[item.m_Uuid.AsString()] = item
        return found.values()


def drill_of(item):
    if item.Type() == pcbnew.PCB_VIA_T:
        return item.GetDrillValue()
    return max(item.GetDrillSize()) if item.Type() == pcbnew.PCB_PAD_T else 0


def inside(x, y, g):
    """Is a spot (board mm) at least g from the board edge and the notch?"""
    (x0, x1, y0, _), = NOTCH.values() or [(-9, -9, 99, 0)]
    return g <= x <= bw - g and g <= y <= bh - g and not (x0 - g < x < x1 + g and y > y0 - g)


def step_aside(board, t):
    """Move a track that is now a hair too close to a pad 0.015 mm away from it, with the tracks joined to it."""
    for p in board.GetPads():
        if p.GetNetCode() == t.GetNetCode() or not p.IsOnLayer(t.GetLayer()):
            continue
        if not p.GetEffectiveShape(t.GetLayer()).Collide(t.GetEffectiveShape(t.GetLayer()), mm(GAP)):
            continue
        away = t.GetCenter() - p.GetPosition()
        # along the axis on which the track lies outside the pad
        size = p.GetBoundingBox()
        if abs(away.x) / size.GetWidth() > abs(away.y) / size.GetHeight():
            move = pcbnew.VECTOR2I(mm(0.015) if away.x > 0 else -mm(0.015), 0)
        else:
            move = pcbnew.VECTOR2I(0, mm(0.015) if away.y > 0 else -mm(0.015))
        for old in (pcbnew.VECTOR2I(t.GetStart()), pcbnew.VECTOR2I(t.GetEnd())):
            for o in board.GetTracks():
                if o.Type() == pcbnew.PCB_TRACE_T and o.GetNetCode() == t.GetNetCode() and o.GetLayer() == t.GetLayer():
                    if o.GetStart() == old:
                        o.SetStart(old + move)
                    if o.GetEnd() == old:
                        o.SetEnd(old + move)
        return 1
    return 0


def widen(board, near):
    """Give the supply tracks as much copper as fits, up to 0.5 mm."""
    grown = 0
    for t in list(board.GetTracks()):
        if t.Type() != pcbnew.PCB_TRACE_T or t.GetNetname() not in C.POWER or t.GetNetname() == "GND":
            continue
        a, b, la = t.GetStart(), t.GetEnd(), t.GetLayer()
        around = [o for o in near.near(min(a.x, b.x), min(a.y, b.y), max(a.x, b.x), max(a.y, b.y)) if o.GetNetCode() != t.GetNetCode()]
        for w in (0.5, 0.4, 0.3, 0.2, 0.15):
            if w <= t.GetWidth() / 1e6 or not all(inside(p.x / 1e6 - OFF, p.y / 1e6 - OFF, EDGE + w / 2 + 0.01) for p in (a, b)):
                continue
            line = pcbnew.SHAPE_SEGMENT(a, b, mm(w))
            ok = True
            for o in around:
                if o.IsOnLayer(la) and o.GetEffectiveShape(la).Collide(line, mm(GAP + 0.005)):
                    ok = False
                elif drill_of(o) and pcbnew.SEG(a, b).Distance(o.GetPosition()) < drill_of(o) / 2 + mm(w / 2 + HOLE_GAP + 0.005):
                    ok = False
                if not ok:
                    break
            if ok:
                t.SetWidth(mm(w))
                grown += 1
                break
    return grown


def stitch(board, near, net, x0, y0, x1, y1, step):
    """Add vias where the same net already has copper on at least two layers and nothing else is in the way."""
    code = board.FindNet(net).GetNetCode()
    zones = [z for z in board.Zones() if z.GetNetCode() == code]
    keepouts = [z for fp in board.GetFootprints() for z in fp.Zones() if z.GetIsRuleArea()]
    added = 0
    y = y0
    while y <= y1:
        x = x0
        while x <= x1:
            at = pcbnew.VECTOR2I(mm(OFF + x), mm(OFF + y))
            if inside(x, y, EDGE + VIA / 2 + 0.01) and not any(z.Outline().Collide(at, mm(0.2)) for z in keepouts) and sum(z.HitTestFilledArea(z.GetLayer(), at, 0) for z in zones) >= 2:
                spot, hole = pcbnew.SHAPE_CIRCLE(at, mm(VIA / 2)), pcbnew.SHAPE_CIRCLE(at, mm(DRILL / 2))
                ok = True
                for o in near.near(at.x, at.y, at.x, at.y):
                    if drill_of(o) and (o.GetPosition() - at).EuclideanNorm() < (mm(0.6) if o.GetNetCode() == code else drill_of(o) / 2 + mm(VIA / 2 + HOLE_GAP + 0.005)):
                        ok = False
                    elif o.GetNetCode() == code and (o.Type() != pcbnew.PCB_PAD_T or o.GetParentFootprint().GetReference() == "BT1"):
                        continue                          # the battery's hand-soldered pads may have vias in them
                    else:
                        for la in o.GetLayerSet().CuStack():
                            if o.GetEffectiveShape(la).Collide(hole, mm(HOLE_GAP + 0.005)) or o.GetEffectiveShape(la).Collide(spot, mm(GAP + 0.005)):
                                ok = False
                                break
                    if not ok:
                        break
                if ok:
                    v = pcbnew.PCB_VIA(board)
                    v.SetPosition(at)
                    v.SetWidth(mm(VIA))
                    v.SetDrill(mm(DRILL))
                    v.SetNetCode(code)
                    board.Add(v)
                    near.add(v)
                    added += 1
            x += step
        y += step
    return added


def load():
    write_project()
    board = pcbnew.LoadBoard(PCB)
    assert pcbnew.ImportSpecctraSES(board, "route/board.ses")
    necks = []                                        # the router necks some tracks down where they pass a pad
    for t in board.GetTracks():
        if t.Type() == pcbnew.PCB_VIA_T:
            t.SetWidth(mm(VIA))
        elif t.GetWidth() < mm(TRACK):
            t.SetWidth(mm(TRACK))
            necks.append(t)
    print("necked tracks:", len(necks), "moved away from a pad:", sum(step_aside(board, t) for t in necks))
    again = True
    while again:                                      # stubs that lead nowhere
        board.BuildConnectivity()
        conn = board.GetConnectivity()
        loose = [t for t in board.GetTracks() if t.Type() == pcbnew.PCB_TRACE_T and conn.TestTrackEndpointDangling(t, False)]
        for t in loose:
            board.Delete(t)
        again = bool(loose)
    write_copper(board)
    board.Save(PCB)


def finish():
    board = pcbnew.LoadBoard(PCB)
    if os.path.exists("route/closed.txt"):
        read_closed(board)
    near = Neighbours(board)
    print("supply tracks widened:", widen(board, near))
    planes = {z.GetLayer() for z in board.Zones()}
    free = [la for la in board.GetEnabledLayers().CuStack() if la not in planes]
    for la in free:
        zone(board, "GND", la, outline(EDGE + 0.05))
        for i, (net, x0, y0, x1, y1) in enumerate(POURS):
            zone(board, net, la, [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]).SetAssignedPriority(2 + i)
    fill = pcbnew.ZONE_FILLER(board)
    fill.Fill(board.Zones())
    if not MICRO:
        print("vias added:", [(n, stitch(board, near, n, *box, 0.15)) for n, *box in POURS], "GND", stitch(board, near, "GND", 0.5, 0.5, bw - 0.5, bh - 0.5, 1.5))
    fill.Fill(board.Zones())
    board.BuildConnectivity()
    conn = board.GetConnectivity()
    lost = []                                         # added vias that join two bits of copper but no part
    for t in board.GetTracks():
        if t.Type() == pcbnew.PCB_VIA_T and t.GetNetname() in C.POWER and not reach(conn, t, pcbnew.PCB_PAD_T):
            lost.append(t)
    for t in lost:
        board.Delete(t)
    print("loose vias removed:", len(lost))
    fill.Fill(board.Zones())
    board.Save(PCB)
    board.BuildConnectivity()
    print("tracks", sum(t.Type() == pcbnew.PCB_TRACE_T for t in board.GetTracks()), "vias", sum(t.Type() == pcbnew.PCB_VIA_T for t in board.GetTracks()),
          "still open", board.GetConnectivity().GetUnconnectedCount(False))


{"pads": pads, "export": export, "import": load, "finish": finish}[sys.argv[1]]()
