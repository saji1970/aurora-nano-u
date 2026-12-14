"""Generate the KiCad project for the Aurora right-temple touchpad from design.py.

Adapted from hardware/nano-u-daughter/build.py (same flow, same file layout),
plus generated electrode pads, keep-out areas and the pre-routed Tx feed lines.

Run with KiCad's own Python (it needs the `pcbnew` module):

    make -C hardware/temple-touchpad

Steps:
  1. schematic  -> kicad/aurora_temple_touchpad.kicad_sch (symbols from KiCad's
     stock libraries, every pin tied to its net with a label)
  2. pcb        -> kicad/aurora_temple_touchpad.kicad_pcb (footprints placed,
     nets assigned, outline, ground pours, design rules)
  3. dsn        -> exports the Specctra DSN for Freerouting
  4. import     -> imports Freerouting's SES and refills the ground pours
"""

import math
import os
import sys
import uuid
from collections import OrderedDict, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import design as D  # noqa: E402
from sexpr import Sym, dump, find, find_all, parse  # noqa: E402

PROJECT = D.PROJECT
OUT = os.path.join(HERE, "kicad")
def _kicad_share():
    if os.environ.get("KICAD_SHARE"):
        return os.environ["KICAD_SHARE"]
    for d in ("/Applications/KiCad/KiCad.app/Contents/SharedSupport", "/usr/share/kicad"):
        if os.path.isdir(d):
            return d
    return "/usr/share/kicad"


KICAD_SHARE = _kicad_share()
LOCAL_SYM_DIR = os.path.join(HERE, "symbols")  # project symbols (the IQS7211E)
SYM_DIR = os.path.join(KICAD_SHARE, "symbols")
FP_DIR = os.path.join(KICAD_SHARE, "footprints")

# Stable UUIDs so regenerating gives a clean diff.
NS = uuid.UUID("3c1f8a52-7d2e-4b9a-8e61-0f4d2a7c9b13")


def uid(*parts):
    return str(uuid.uuid5(NS, "/".join(str(p) for p in parts)))


ROOT_UUID = uid("root")


def S(x):
    return Sym(x)


# ---------------------------------------------------------------------------
# Symbol library access
# ---------------------------------------------------------------------------

_lib_cache = {}


def load_lib(lib):
    if lib not in _lib_cache:
        path = os.path.join(SYM_DIR, lib + ".kicad_sym")
        local = os.path.join(LOCAL_SYM_DIR, lib + ".kicad_sym")
        if os.path.exists(local):
            path = local
        if os.path.isdir(path.replace(".kicad_sym", ".kicad_symdir")):
            # KiCad 10 may ship a library as a folder of one file per symbol.
            d = path.replace(".kicad_sym", ".kicad_symdir")
            syms = {}
            for f in os.listdir(d):
                if f.endswith(".kicad_sym"):
                    with open(os.path.join(d, f)) as fh:
                        tree = parse(fh.read())
                    for s in find_all(tree, "symbol"):
                        syms[s[1]] = s
            _lib_cache[lib] = syms
        else:
            with open(path) as fh:
                tree = parse(fh.read())
            _lib_cache[lib] = {s[1]: s for s in find_all(tree, "symbol")}
    return _lib_cache[lib]


def rename_units(node, old, new):
    out = []
    for x in node:
        if isinstance(x, list) and x and x[0] == "symbol" and isinstance(x[1], str) \
                and x[1].startswith(old + "_"):
            x = [x[0], new + x[1][len(old):]] + x[2:]
        out.append(x)
    return out


def get_symbol(lib_id):
    """Return a flattened symbol node named lib_id, ready for lib_symbols."""
    lib, name = lib_id.split(":", 1)
    syms = load_lib(lib)
    if name not in syms:
        raise KeyError(f"symbol {lib_id} not found")
    node = syms[name]
    ext = find(node, "extends")
    if ext:
        parent = get_symbol(f"{lib}:{ext[1]}")
        pname = ext[1]
        body = rename_units([x for x in parent[2:]], pname, name)
        child_props = {p[1]: p for p in find_all(node, "property")}
        merged = []
        for x in body:
            if isinstance(x, list) and x and x[0] == "property" and x[1] in child_props:
                merged.append(child_props.pop(x[1]))
            else:
                merged.append(x)
        # insert child-only properties after the parent's properties
        idx = max(i for i, x in enumerate(merged)
                  if isinstance(x, list) and x and x[0] == "property") + 1
        merged[idx:idx] = list(child_props.values())
        node = [S("symbol"), name] + merged
    return [S("symbol"), lib_id] + [x for x in node[2:]]


def symbol_pins(sym):
    """{pin number: (x, y, angle, length, etype)} for unit 0/1, symbol coords (y up)."""
    pins = {}
    for sub in find_all(sym, "symbol"):
        parts = sub[1].rsplit("_", 2)
        unit = int(parts[-2])
        if unit not in (0, 1):
            continue
        for p in find_all(sub, "pin"):
            at = find(p, "at")
            num = find(p, "number")[1]
            ln = find(p, "length")
            pins[num] = (float(at[1]), float(at[2]), float(at[3]) if len(at) > 3 else 0.0,
                         float(ln[1]) if ln else 0.0, str(p[1]))
    return pins


def symbol_pin_names(sym):
    """{pin number: pin name} for unit 0/1."""
    names = {}
    for sub in find_all(sym, "symbol"):
        if int(sub[1].rsplit("_", 2)[-2]) not in (0, 1):
            continue
        for p in find_all(sub, "pin"):
            names[find(p, "number")[1]] = find(p, "name")[1]
    return names


def symbol_bbox(sym):
    xs, ys = [], []
    for sub in find_all(sym, "symbol"):
        for g in sub[2:]:
            if not isinstance(g, list):
                continue
            if g[0] == "rectangle":
                for k in ("start", "end"):
                    pt = find(g, k)
                    xs.append(float(pt[1])); ys.append(float(pt[2]))
            elif g[0] == "polyline":
                for pt in find_all(find(g, "pts"), "xy"):
                    xs.append(float(pt[1])); ys.append(float(pt[2]))
            elif g[0] == "circle":
                c = find(g, "center"); r = float(find(g, "radius")[1])
                xs += [float(c[1]) - r, float(c[1]) + r]; ys += [float(c[2]) - r, float(c[2]) + r]
    for (x, y, *_r) in symbol_pins(sym).values():
        xs.append(x); ys.append(y)
    if not xs:
        return (-2.54, -2.54, 2.54, 2.54)
    return (min(xs), min(ys), max(xs), max(ys))


# ---------------------------------------------------------------------------
# Schematic
# ---------------------------------------------------------------------------

GRID = 1.27


def snap(v, g=GRID):
    return round(v / g) * g


def font(size=1.27, hide=False, justify=None):
    e = [S("effects"), [S("font"), [S("size"), size, size]]]
    if justify:
        e.append([S("justify")] + [S(j) for j in justify.split()])
    if hide:
        e.append([S("hide"), S("yes")])
    return e


def prop(name, value, x, y, hide=False, angle=0, justify=None):
    return [S("property"), name, value, [S("at"), x, y, angle], font(hide=hide, justify=justify)]


def place_symbol(lib_id, ref, value, x, y, footprint="", extra=None, unit=1, in_bom=True, dnp=False):
    sym = get_symbol(lib_id)
    x0, y0, x1, y1 = symbol_bbox(sym)
    pins = symbol_pins(sym)
    node = [S("symbol"), [S("lib_id"), lib_id], [S("at"), x, y, 0], [S("unit"), unit],
            [S("exclude_from_sim"), S("no")], [S("in_bom"), S("yes" if in_bom else "no")],
            [S("on_board"), S("yes" if not ref.startswith("#") else "no")], [S("dnp"), S("yes" if dnp else "no")],
            [S("uuid"), uid("sym", ref)]]
    node.append(prop("Reference", ref, x, snap(y - y1 - 2.0), hide=ref.startswith("#")))
    node.append(prop("Value", value, x, snap(y - y0 + 2.0)))
    node.append(prop("Footprint", footprint, x, y, hide=True))
    node.append(prop("Datasheet", "", x, y, hide=True))
    for k, v in (extra or {}).items():
        node.append(prop(k, v, x, y, hide=True))
    for num in pins:
        node.append([S("pin"), num, [S("uuid"), uid("pin", ref, num)]])
    node.append([S("instances"), [S("project"), PROJECT,
                                  [S("path"), "/" + ROOT_UUID, [S("reference"), ref], [S("unit"), unit]]]])
    return node, sym, pins


def pin_point(x, y, pin):
    px, py, ang, *_ = pin
    return snap(x + px), snap(y - py), ang


def label_at(net, px, py, ang, key):
    """Wire stub of 2.54 mm away from the body, then a label."""
    # pin angle points from the connection point into the body; go the other way
    dx, dy = {0: (-1, 0), 180: (1, 0), 90: (0, 1), 270: (0, -1)}[int(ang) % 360]
    ex, ey = px + dx * 2.54, py + dy * 2.54
    wire = [S("wire"), [S("pts"), [S("xy"), px, py], [S("xy"), ex, ey]],
            [S("stroke"), [S("width"), 0], [S("type"), S("default")]], [S("uuid"), uid("w", key)]]
    langle = {(-1, 0): 180, (1, 0): 0, (0, 1): 270, (0, -1): 90}[(dx, dy)]
    just = "right bottom" if langle in (180, 270) else "left bottom"
    lab = [S("global_label"), net, [S("shape"), S("passive")], [S("at"), ex, ey, langle], font(justify=just), [S("uuid"), uid("l", key)]]
    return [wire, lab]


def build_schematic():
    lib_symbols = OrderedDict()
    items = []
    groups = OrderedDict()
    for p in D.PARTS:
        groups.setdefault(p["group"], []).append(p)

    col_x = 30.48
    for gname, parts in groups.items():
        y = 38.1
        col_w = 0
        items.append([S("text"), gname, [S("at"), col_x, snap(y - 10), 0],
                      [S("effects"), [S("font"), [S("size"), 2, 2], [S("bold"), S("yes")]],
                       [S("justify"), S("left"), S("bottom")]], [S("uuid"), uid("t", gname)]])
        for p in parts:
            sym = get_symbol(p["symbol"])
            x0, y0, x1, y1 = symbol_bbox(sym)
            longest = max(len(n) for n in list(p["pins"].values()) + ["X"]) * 1.1 + 4
            x = snap(col_x + longest - x0, 2.54)
            vpins = [p["pins"].get(int(n) if n.isdigit() else n, "") or "" for n, pin in symbol_pins(sym).items()
                     if int(pin[2]) % 180 == 90]
            vext = (max(len(n) for n in vpins) * 0.8 + 2) if any(vpins) else 0
            if y + (y1 - y0) + 2 * vext + 8 > 235 and col_w:
                col_x = snap(col_x + col_w + 12, 2.54); y = 38.1; col_w = 0
                x = snap(col_x + longest - x0, 2.54)
            sy = snap(y + y1 + 4 + vext, 2.54)
            extra = {"MPN": p["mpn"]}
            if p.get("note"):
                extra["Note"] = p["note"]
            node, sym, pins = place_symbol(p["symbol"], p["ref"], p["value"], x, sy,
                                           p["footprint"], extra, in_bom=p.get("in_bom", True),
                                           dnp=p.get("dnp", False))
            lib_symbols[p["symbol"]] = sym
            items.append(node)
            for num, pin in pins.items():
                key_num = int(num) if num.isdigit() else num
                net = p["pins"].get(key_num, p["pins"].get(num))
                px, py, ang = pin_point(x, sy, pin)
                if net is None:
                    items.append([S("no_connect"), [S("at"), px, py], [S("uuid"), uid("nc", p["ref"], num)]])
                else:
                    items += label_at(net, px, py, ang, f"{p['ref']}.{num}")
            w = (x1 - x0) + 2 * longest
            col_w = max(col_w, w)
            y = sy - y0 + 6 + vext
        col_x = snap(col_x + col_w + 12, 2.54)

    # Power flags so ERC knows these nets are driven from off-board.
    fx = 30.48
    for i, net in enumerate(D.POWER_NETS):
        ref = f"#FLG{i+1:02d}"
        x, y = snap(fx + i * 22.86, 2.54), 254.0
        node, sym, pins = place_symbol("power:PWR_FLAG", ref, "PWR_FLAG", x, y, in_bom=False)
        lib_symbols["power:PWR_FLAG"] = sym
        items.append(node)
        px, py, ang = pin_point(x, y, pins["1"])
        items += label_at(net, px, py, 90, f"{ref}.1")  # label below the flag

    sch = [S("kicad_sch"), [S("version"), 20231120], [S("generator"), "aurora_build"],
           [S("generator_version"), "1.0"], [S("uuid"), ROOT_UUID], [S("paper"), "A3"],
           [S("title_block"), [S("title"), D.TITLE], [S("rev"), D.REV],
            [S("company"), "Aurora"], [S("comment"), 1, "Generated by hardware/temple-touchpad/build.py from design.py"]],
           [S("lib_symbols")] + list(lib_symbols.values())]
    sch += items
    sch.append([S("sheet_instances"), [S("path"), "/", [S("page"), "1"]]])
    path = os.path.join(OUT, PROJECT + ".kicad_sch")
    with open(path, "w") as fh:
        fh.write(dump(sch) + "\n")
    return path


def write_project():
    import json
    pro = {
        "board": {"design_settings": {"defaults": {"board_outline_line_width": 0.05}}},
        "meta": {"filename": PROJECT + ".kicad_pro", "version": 1},
        "net_settings": {
            "classes": [
                {"name": "Default", "clearance": D.DEFAULT_CLEARANCE, "track_width": D.DEFAULT_TRACK,
                 "via_diameter": 0.55, "via_drill": 0.3, "diff_pair_width": 0.15, "diff_pair_gap": 0.15,
                 "microvia_diameter": 0.3, "microvia_drill": 0.1, "wire_width": 6, "bus_width": 12,
                 "line_style": 0, "pcb_color": "rgba(0, 0, 0, 0.000)", "schematic_color": "rgba(0, 0, 0, 0.000)",
                 "priority": 2147483647},
            ] + [
                {"name": n, "clearance": c["clearance"], "track_width": c["track"],
                 "via_diameter": 0.55, "via_drill": 0.3, "diff_pair_width": 0.15, "diff_pair_gap": 0.15,
                 "microvia_diameter": 0.3, "microvia_drill": 0.1, "wire_width": 6, "bus_width": 12,
                 "line_style": 0, "pcb_color": "rgba(0, 0, 0, 0.000)", "schematic_color": "rgba(0, 0, 0, 0.000)",
                 "priority": i}
                for i, (n, c) in enumerate(D.NET_CLASSES.items())
            ],
            "meta": {"version": 3},
            "netclass_assignments": None,
            "netclass_patterns": [{"netclass": n, "pattern": net}
                                  for n, c in D.NET_CLASSES.items() for net in c["nets"]],
        },
        "sheets": [[ROOT_UUID, "Root"]],
    }
    with open(os.path.join(OUT, PROJECT + ".kicad_pro"), "w") as fh:
        json.dump(pro, fh, indent=2)
    # Project symbol library for the Aurora-Nano-U chip.
    with open(os.path.join(OUT, "sym-lib-table"), "w") as fh:
        fh.write('(sym_lib_table\n  (version 7)\n  (lib (name "Aurora")(type "KiCad")'
                 '(uri "${KIPRJMOD}/../symbols/Aurora.kicad_sym")(options "")(descr "Aurora touchpad parts"))\n)\n')


# ---------------------------------------------------------------------------
# PCB
# ---------------------------------------------------------------------------

def build_pcb(route=True):
    import pcbnew

    mm = pcbnew.FromMM
    board = pcbnew.BOARD()
    board.SetCopperLayerCount(2)
    ds = board.GetDesignSettings()
    ds.SetBoardThickness(mm(D.BOARD_THICKNESS))
    ds.m_TrackMinWidth = mm(0.1)
    ds.m_MinClearance = mm(0.1)
    ds.m_ViasMinSize = mm(0.55)
    ds.m_MinThroughDrill = mm(0.3)
    ds.m_HoleToHoleMin = mm(0.25)
    ds.m_CopperEdgeClearance = mm(D.EDGE_CLEARANCE)
    ds.m_SolderMaskMinWidth = 0

    OX, OY = 100.0, 100.0  # board origin on the page

    def P(x, y):
        return pcbnew.VECTOR2I(mm(OX + x), mm(OY + y))

    # Outline: rounded rectangle on Edge.Cuts
    W, H, R = D.BOARD_W, D.BOARD_H, D.CORNER_R

    def seg(a, b):
        s = pcbnew.PCB_SHAPE(board, pcbnew.SHAPE_T_SEGMENT)
        s.SetStart(P(*a)); s.SetEnd(P(*b)); s.SetLayer(pcbnew.Edge_Cuts); s.SetWidth(mm(0.05))
        board.Add(s)

    def arc(c, start, mid, end):
        s = pcbnew.PCB_SHAPE(board, pcbnew.SHAPE_T_ARC)
        s.SetArcGeometry(P(*start), P(*mid), P(*end)); s.SetLayer(pcbnew.Edge_Cuts); s.SetWidth(mm(0.05))
        board.Add(s)

    k = R * (1 - math.sqrt(0.5))
    seg((R, 0), (W - R, 0)); seg((W, R), (W, H - R)); seg((W - R, H), (R, H)); seg((0, H - R), (0, R))
    arc(None, (W - R, 0), (W - k, k), (W, R))
    arc(None, (W, H - R), (W - k, H - k), (W - R, H))
    arc(None, (R, H), (k, H - k), (0, H - R))
    arc(None, (0, R), (k, k), (R, 0))

    # Nets
    nets = {}
    all_nets = sorted({n for p in D.PARTS for n in p["pins"].values()})
    for n in all_nets:
        ni = pcbnew.NETINFO_ITEM(board, n)
        board.Add(ni)
        nets[n] = ni

    # Footprints
    for p in D.PARTS:
        # Pins left unconnected in the schematic get KiCad's own
        # "unconnected-(REF-NAME-PadN)" net, so the board matches the schematic.
        pin_names = symbol_pin_names(get_symbol(p["symbol"]))
        for num, pname in pin_names.items():
            key = int(num) if num.isdigit() else num
            if key not in p["pins"] and num not in p["pins"]:
                n = f"unconnected-({p['ref']}-{pname}-Pad{num})"
                if n not in nets:
                    ni = pcbnew.NETINFO_ITEM(board, n)
                    board.Add(ni)
                    nets[n] = ni
        lib, name = p["footprint"].split(":", 1) if p["footprint"] else ("", "")
        if p.get("electrode"):
            fp = make_electrode(board, p["electrode"])
        else:
            fp = pcbnew.FootprintLoad(os.path.join(FP_DIR, lib + ".pretty"), name)
        if fp is None:
            raise KeyError(f"footprint {p['footprint']} not found")
        fp.SetParent(board)
        fp.SetReference(p["ref"])
        fp.SetValue(p["value"])
        if p["footprint"]:
            fp.SetFPIDAsString(p["footprint"])
        fp.SetPath(pcbnew.KIID_PATH("/" + uid("sym", p["ref"])))
        try:
            fp.SetSheetname("Root"); fp.SetSheetfile(PROJECT + ".kicad_sch")
        except AttributeError:
            pass
        board.Add(fp)
        if p.get("dnp"):
            fp.SetDNP(True)
        x, y, rot, side = p["at"]
        fp.SetOrientationDegrees(rot)
        if side == "bottom":
            fp.Flip(fp.GetPosition(), pcbnew.FLIP_DIRECTION_LEFT_RIGHT
                    if hasattr(pcbnew, "FLIP_DIRECTION_LEFT_RIGHT") else False)
        # put the courtyard (or pad) bounding-box centre at the requested point
        if p.get("electrode"):
            e = p["electrode"]
            fp.SetPosition(P(*e["center"]))
            for pad in fp.Pads():
                pad.SetNet(nets[e["net"]])
            fp.Reference().SetLayer(pcbnew.F_Fab)
            fp.Reference().SetTextSize(pcbnew.VECTOR2I(mm(0.6), mm(0.6)))
            fp.Reference().SetTextThickness(mm(0.08))
            fp.Value().SetVisible(False)
            fp.SetField("Note", p["note"]); fp.GetField("Note").SetVisible(False)
            fp.SetField("MPN", p["mpn"]); fp.GetField("MPN").SetVisible(False)
            continue
        bb = fp.GetBoundingBox(False) if fp.GetBoundingBox(False).GetWidth() else fp.GetBoundingBox()
        c = bb.GetCenter()
        pos = fp.GetPosition()
        target = P(x, y)
        fp.SetPosition(pcbnew.VECTOR2I(pos.x + target.x - c.x, pos.y + target.y - c.y))
        for pad in fp.Pads():
            num = pad.GetNumber()
            key = int(num) if num.isdigit() else num
            net = p["pins"].get(key) if key in p["pins"] else p["pins"].get(num)
            if net is None and num == "":
                continue
            if net is None and num in pin_names:
                net = f"unconnected-({p['ref']}-{pin_names[num]}-Pad{num})"
            if net is not None:
                pad.SetNet(nets[net])
        # keep reference text small on this tiny board
        fp.SetField("MPN", p["mpn"])
        fp.GetField("MPN").SetVisible(False)
        if p.get("note"):
            fp.SetField("Note", p["note"]); fp.GetField("Note").SetVisible(False)
        # references go on the fab layer: the board is too small for silk text
        fp.Reference().SetLayer(pcbnew.B_Fab if side == "bottom" else pcbnew.F_Fab)
        fp.Reference().SetTextSize(pcbnew.VECTOR2I(mm(0.5), mm(0.5)))
        fp.Reference().SetTextThickness(mm(0.08))
        fp.Value().SetVisible(False)

    # Pre-routed Tx feed lines (bottom copper, locked so the autorouter keeps them)
    add_feed_lines(board, nets, P)

    # Ground pours on both sides of the controller zone only (none under the
    # touch area: ground there would steal the finger's field)
    for layer in (pcbnew.F_Cu, pcbnew.B_Cu):
        z = pcbnew.ZONE(board)
        z.SetLayer(layer)
        z.SetNet(nets["GND"])
        z.SetLocalClearance(mm(0.2))
        z.SetMinThickness(mm(0.15))
        z.SetPadConnection(pcbnew.ZONE_CONNECTION_THERMAL)
        z.SetThermalReliefGap(mm(0.2))
        z.SetThermalReliefSpokeWidth(mm(0.25))
        z.SetIsFilled(False)
        ol = z.Outline()
        ol.NewOutline()
        for (x, y) in ((0, 0), (D.CTRL_ZONE_X, 0), (D.CTRL_ZONE_X, H), (0, H)):
            ol.Append(mm(OX + x), mm(OY + y))
        board.Add(z)

    # Stiffener drawing for the flex order (User.1, exported as its own Gerber):
    # a filled outline of the stiffener on the top (touch) side, behind the
    # controller zone, opposite J1/U1. The note sits off the board, as JLCPCB asks.
    sx = D.STIFFENER_X
    poly = pcbnew.PCB_SHAPE(board, pcbnew.SHAPE_T_POLY)
    poly.SetPolyPoints([P(0, 0), P(sx, 0), P(sx, H), P(0, H)])
    poly.SetFilled(True); poly.SetLayer(pcbnew.User_1); poly.SetWidth(0)
    board.Add(poly)
    txt = pcbnew.PCB_TEXT(board)
    txt.SetText("STIFFENER (hatched area): FR4 0.2 mm on TOP side, 0-%g mm from the connector end" % sx)
    txt.SetLayer(pcbnew.User_1); txt.SetPosition(P(W / 2, -2.0))
    txt.SetTextSize(pcbnew.VECTOR2I(mm(1.0), mm(1.0))); txt.SetTextThickness(mm(0.12))
    board.Add(txt)

    # Title block
    tb = board.GetTitleBlock()
    tb.SetTitle(D.TITLE); tb.SetRevision(D.REV); tb.SetCompany("Aurora")
    tb.SetComment(0, "Generated by hardware/temple-touchpad/build.py")

    path = os.path.join(OUT, PROJECT + ".kicad_pcb")
    board.Save(path)
    return path


def make_electrode(board, e):
    """A footprint with one copper pad per rectangle (all pad "1", so one net)
    and no mask or paste opening. Pad positions are relative to e["center"]."""
    import pcbnew
    mm = pcbnew.FromMM
    fp = pcbnew.FOOTPRINT(board)
    fp.SetAttributes(pcbnew.FP_SMD | pcbnew.FP_EXCLUDE_FROM_BOM | pcbnew.FP_EXCLUDE_FROM_POS_FILES)
    cx, cy = e["center"]
    for (x0, y0, x1, y1) in e["rects"]:
        pad = pcbnew.PAD(fp)
        pad.SetNumber("1")
        pad.SetAttribute(pcbnew.PAD_ATTRIB_SMD)
        pad.SetShape(pcbnew.PAD_SHAPE_RECT)
        pad.SetSize(pcbnew.VECTOR2I(mm(x1 - x0), mm(y1 - y0)))
        ls = pcbnew.LSET()
        ls.AddLayer(pcbnew.F_Cu if e["layer"] == "F.Cu" else pcbnew.B_Cu)
        pad.SetLayerSet(ls)
        pad.SetPosition(pcbnew.VECTOR2I(mm((x0 + x1) / 2 - cx), mm((y0 + y1) / 2 - cy)))
        fp.Add(pad)
    return fp


def add_feed_lines(board, nets, P):
    """Column k's feed line runs at y = FEED_Y0 + k * FEED_PITCH from the
    controller zone to under column k, then straight up into the bar. Lines
    for nearer columns sit closer to the bars and end first, so none cross."""
    import pcbnew
    mm = pcbnew.FromMM

    def track(a, b, net):
        t = pcbnew.PCB_TRACK(board)
        t.SetStart(P(*a)); t.SetEnd(P(*b))
        t.SetWidth(mm(D.FEED_W)); t.SetLayer(pcbnew.B_Cu)
        t.SetNet(nets[net]); t.SetLocked(True)
        board.Add(t)

    for k in range(D.N_COLS):
        y = D.feed_y(k + 1)
        x = D.col_x(k)
        net = f"COL{k + 1}"
        fx = x + D.FEED_DX
        track((D.FEED_LANE_X[k + 1], y), (fx, y), net)
        track((fx, y), (fx, D.FEED_VIAS[k][2]), net)
    # The hand routes between U1 and the touch area
    for net, layer, pts in D.HAND_ROUTES:
        for a, b in zip(pts, pts[1:]):
            t = pcbnew.PCB_TRACK(board)
            t.SetStart(P(*a)); t.SetEnd(P(*b))
            t.SetWidth(mm(D.FEED_W)); t.SetLayer(pcbnew.F_Cu if layer == "F.Cu" else pcbnew.B_Cu)
            t.SetNet(nets[net]); t.SetLocked(True)
            board.Add(t)
    # Bridges joining each column's pieces under the rows
    for net, x, ya, yb in D.SENSOR_BRIDGES:
        t = pcbnew.PCB_TRACK(board)
        t.SetStart(P(x, ya)); t.SetEnd(P(x, yb))
        t.SetWidth(mm(D.BRIDGE_W)); t.SetLayer(pcbnew.B_Cu)
        t.SetNet(nets[net]); t.SetLocked(True)
        board.Add(t)
    vias = list(D.HAND_VIAS) + list(D.FEED_VIAS)
    vias += [(n, x, ya) for n, x, ya, yb in D.SENSOR_BRIDGES] + [(n, x, yb) for n, x, ya, yb in D.SENSOR_BRIDGES]
    for net, x, y in vias:
        v = pcbnew.PCB_VIA(board)
        v.SetPosition(P(x, y)); v.SetWidth(mm(D.VIA_D)); v.SetDrill(mm(D.VIA_DRILL))
        v.SetNet(nets[net]); v.SetLocked(True)
        board.Add(v)


def keepout(board, layer, pts, P, vias=True):
    import pcbnew
    z = pcbnew.ZONE(board)
    z.SetIsRuleArea(True)
    z.SetLayer(layer)
    z.SetDoNotAllowTracks(True)
    z.SetDoNotAllowVias(vias)
    z.SetDoNotAllowPads(False)
    z.SetDoNotAllowFootprints(False)
    z.SetDoNotAllowZoneFills(True)
    ol = z.Outline()
    ol.NewOutline()
    for (x, y) in pts:
        a = P(x, y)
        ol.Append(a.x, a.y)
    board.Add(z)


def export_dsn():
    """Export only the controller zone to Freerouting.

    The touch area and the sense lines out of U1 are already wired (electrodes,
    Tx feed lines and the fixed hand routes from design.py), so the autorouter
    gets a board cut off just past the zone edge, with no electrodes and the
    fixed routes clipped there. It only routes power, ground and I2C; its
    routes are then imported into the full board.
    """
    import pcbnew
    mm = pcbnew.FromMM
    path = os.path.join(OUT, PROJECT + ".kicad_pcb")
    board = pcbnew.LoadBoard(path)
    for z in list(board.Zones()):
        board.Remove(z)
    for fp in list(board.GetFootprints()):
        if fp.GetReference().startswith("E"):
            board.Remove(fp)
    OX = OY = 100.0
    xe = D.CTRL_ZONE_X + 0.6
    xc = mm(OX + xe - 0.3)
    # Keep the fixed routes inside the zone, cut those that leave it at the edge
    for t in list(board.GetTracks()):
        if t.Type() == pcbnew.PCB_VIA_T:
            continue
        a, b = t.GetStart(), t.GetEnd()
        if a.x > xc and b.x > xc:
            board.Remove(t)
        elif b.x > xc:
            t.SetEnd(pcbnew.VECTOR2I(xc, b.y))
        elif a.x > xc:
            t.SetStart(pcbnew.VECTOR2I(xc, a.y))
    for d in list(board.GetDrawings()):
        if d.GetLayer() == pcbnew.Edge_Cuts:
            board.Remove(d)

    def P(x, y):
        return pcbnew.VECTOR2I(mm(OX + x), mm(OY + y))

    pts = [(0, 0), (xe, 0), (xe, D.BOARD_H), (0, D.BOARD_H)]
    for a, b in zip(pts, pts[1:] + pts[:1]):
        sh = pcbnew.PCB_SHAPE(board, pcbnew.SHAPE_T_SEGMENT)
        sh.SetStart(P(*a)); sh.SetEnd(P(*b)); sh.SetLayer(pcbnew.Edge_Cuts); sh.SetWidth(mm(0.05))
        board.Add(sh)
    dsn = os.path.join(OUT, PROJECT + ".dsn")
    if not pcbnew.ExportSpecctraDSN(board, dsn):
        raise RuntimeError("DSN export failed")
    return dsn


def import_ses():
    import pcbnew
    path = os.path.join(OUT, PROJECT + ".kicad_pcb")
    ses = os.path.join(OUT, PROJECT + ".ses")
    board = pcbnew.LoadBoard(path)
    if not pcbnew.ImportSpecctraSES(board, ses):
        raise RuntimeError("SES import failed")
    board.Save(path)
    print("stitching vias:", postroute(board))
    # Freerouting sometimes returns a short "exit stub" lying on top of one of
    # the fixed hand routes; drop any free track that sits wholly on one.
    fixed = [t for t in board.GetTracks() if t.Type() == pcbnew.PCB_TRACE_T and t.IsLocked()]
    for t in [t for t in board.GetTracks() if t.Type() == pcbnew.PCB_TRACE_T and not t.IsLocked()]:
        for f in fixed:
            if f.GetNetCode() == t.GetNetCode() and f.GetLayer() == t.GetLayer() \
                    and f.HitTest(t.GetStart(), 1000) and f.HitTest(t.GetEnd(), 1000):
                board.Remove(t)
                break
    board.Save(path)
    return path


def inside_rounded(x, y, inset):
    """True if (x, y) in board mm lies inside the outline shrunk by inset."""
    W, H, R = D.BOARD_W, D.BOARD_H, D.CORNER_R
    if not (inset <= x <= W - inset and inset <= y <= H - inset):
        return False
    cx = min(max(x, R), W - R)
    cy = min(max(y, R), H - R)
    return math.hypot(x - cx, y - cy) <= R - inset


def stitch_ground(board, pitch=1.4, clear=0.15, via_d=0.55, drill=0.3):
    """Add GND vias on a grid wherever they clear every other net, so the
    top and bottom pours become one ground."""
    import pcbnew
    mm = pcbnew.FromMM
    gnd = board.GetNetInfo().GetNetItem("GND").GetNetCode()
    edge = board.GetBoardEdgesBoundingBox()
    keep = []  # (shape, net) for everything copper
    for t in board.GetTracks():
        keep.append(t)
    for fp in board.GetFootprints():
        for pad in fp.Pads():
            keep.append(pad)
    r = mm(via_d / 2 + clear)
    edge_m = mm(0.6)
    added = 0
    y = edge.GetTop() + edge_m
    while y < edge.GetBottom() - edge_m:
        x = edge.GetLeft() + edge_m
        while x < edge.GetRight() - edge_m:
            pt = pcbnew.VECTOR2I(int(x), int(y))
            ok = inside_rounded(pcbnew.ToMM(x) - 100.0, pcbnew.ToMM(y) - 100.0, via_d / 2 + 0.35) \
                and pcbnew.ToMM(x) - 100.0 < D.CTRL_ZONE_X - via_d / 2 - 0.3
            for it in (keep if ok else []):
                same = it.GetNetCode() == gnd
                margin = mm(0.15) if same else r
                if it.HitTest(pt, margin):
                    ok = False
                    break
                # also keep away from courtyards of parts (no vias under parts)
            if ok:
                for fp in board.GetFootprints():
                    cy = fp.GetCourtyard(pcbnew.F_CrtYd if not fp.IsFlipped() else pcbnew.B_CrtYd)
                    if cy.OutlineCount() and cy.Collide(pt, mm(via_d / 2)):
                        ok = False
                        break
            if ok:
                v = pcbnew.PCB_VIA(board)
                v.SetPosition(pt)
                v.SetWidth(mm(via_d))
                v.SetDrill(mm(drill))
                v.SetNetCode(gnd)
                board.Add(v)
                keep.append(v)
                added += 1
            x += mm(pitch)
        y += mm(pitch)
    return added


def postroute(board=None):
    """After Freerouting: board rules, solid ground connections, stitching vias, refill."""
    import pcbnew
    mm = pcbnew.FromMM
    path = os.path.join(OUT, PROJECT + ".kicad_pcb")
    board = board or pcbnew.LoadBoard(path)
    ds = board.GetDesignSettings()
    ds.m_CopperEdgeClearance = mm(D.EDGE_CLEARANCE)
    ds.m_MinThroughDrill = mm(0.3)   # JLCPCB flex standard via
    ds.m_ViasMinSize = mm(0.55)
    ds.m_TrackMinWidth = mm(0.1)
    for z in [z for z in board.Zones() if not z.GetIsRuleArea()]:
        z.SetPadConnection(pcbnew.ZONE_CONNECTION_FULL)
        z.SetMinThickness(mm(0.15))
        z.SetIslandRemovalMode(pcbnew.ISLAND_REMOVAL_MODE_ALWAYS)
    # Freerouting sometimes necks a track down below the fab minimum where it
    # enters a pad; bring those up to the minimum.
    for t in board.GetTracks():
        if t.Type() == pcbnew.PCB_TRACE_T and t.GetWidth() < mm(0.1):
            t.SetWidth(mm(0.1))
    n = stitch_ground(board)
    pcbnew.ZONE_FILLER(board).Fill(board.Zones())
    n += stitch_islands(board)
    pcbnew.ZONE_FILLER(board).Fill(board.Zones())
    n += stitch_islands(board, via_d=0.55, drill=0.3, clear=0.15)
    pcbnew.ZONE_FILLER(board).Fill(board.Zones())
    n -= prune_stitch_vias(board)
    fill_and_save(board, path)
    return n


def prune_stitch_vias(board):
    """Remove stitching vias that ended up in pour on one side only."""
    import pcbnew
    gnd = board.GetNetInfo().GetNetItem("GND").GetNetCode()
    pours = [z for z in board.Zones() if not z.GetIsRuleArea() and z.GetNetCode() == gnd]
    removed = 0
    for v in [t for t in board.GetTracks() if t.Type() == pcbnew.PCB_VIA_T]:
        if v.GetNetCode() != gnd or v.IsLocked():
            continue
        p = v.GetPosition()
        layers_ok = 0
        for layer in (pcbnew.F_Cu, pcbnew.B_Cu):
            if any(z.GetLayer() == layer and z.GetFilledPolysList(layer).Contains(p) for z in pours):
                layers_ok += 1
        if layers_ok < 2:
            board.Remove(v)
            removed += 1
    return removed


def stitch_islands(board, via_d=0.55, drill=0.3, clear=0.15):
    """Give every ground-pour island with no via one, so none floats."""
    import pcbnew
    mm = pcbnew.FromMM
    gnd = board.GetNetInfo().GetNetItem("GND").GetNetCode()
    items = list(board.GetTracks()) + [p for fp in board.GetFootprints() for p in fp.Pads()]
    added = 0
    for z in [z for z in board.Zones() if not z.GetIsRuleArea()]:
        layer = z.GetLayer()
        polys = z.GetFilledPolysList(layer)
        vias = [t.GetPosition() for t in board.GetTracks()
                if t.Type() == pcbnew.PCB_VIA_T and t.GetNetCode() == gnd]
        for i in range(polys.OutlineCount()):
            ol = polys.Outline(i)
            if any(ol.PointInside(v) for v in vias):
                continue
            bb = ol.BBox()
            done = False
            step = mm(0.1)
            y = bb.GetTop()
            while y <= bb.GetBottom() and not done:
                x = bb.GetLeft()
                while x <= bb.GetRight() and not done:
                    pt = pcbnew.VECTOR2I(int(x), int(y))
                    # the whole via pad must sit inside this island
                    if ol.PointInside(pt):
                        if not any(it.GetNetCode() != gnd and it.HitTest(pt, mm(via_d / 2 + clear))
                                   for it in items):
                            v = pcbnew.PCB_VIA(board)
                            v.SetPosition(pt); v.SetWidth(mm(via_d)); v.SetDrill(mm(drill))
                            v.SetNetCode(gnd); board.Add(v)
                            added += 1
                            done = True
                    x += step
                y += step
            if not done:
                print("note: ground island too small for a via on", board.GetLayerName(layer),
                      "(KiCad removes it when the pour is filled)")
    return added


def fill_and_save(board=None, path=None):
    import pcbnew
    path = path or os.path.join(OUT, PROJECT + ".kicad_pcb")
    board = board or pcbnew.LoadBoard(path)
    pcbnew.ZONE_FILLER(board).Fill(board.Zones())
    board.Save(path)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    step = sys.argv[1] if len(sys.argv) > 1 else "all"
    if step in ("sch", "all"):
        write_project()
        print("schematic:", build_schematic())
    if step in ("pcb", "all"):
        print("pcb:", build_pcb())
    if step in ("dsn", "all"):
        print("dsn:", export_dsn())
    if step == "import":
        print("routed:", import_ses())
    if step == "fill":
        fill_and_save()
    if step == "render_copy":
        # A copy without the stiffener drawing (User.1), for the 3D renders
        import pcbnew
        b = pcbnew.LoadBoard(os.path.join(OUT, PROJECT + ".kicad_pcb"))
        for d in list(b.GetDrawings()):
            if d.GetLayer() == pcbnew.User_1:
                b.Remove(d)
        b.Save(os.path.join(OUT, "render_copy.kicad_pcb"))
