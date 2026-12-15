"""Aurora proof-of-concept glasses frame, parametric CadQuery model.

Ten printed parts:
  front          visor shell that holds the dual birdbath optics, both cameras and the privacy LED
  back_cover     face-side plate: eye windows, nose pads, closes the optics bay (5 x M1.4 screws)
  temple_right   hollow right arm: I/O carrier, touchpad flex behind a 1 mm wall, cable exit;
                 the ear piece behind the ear holds one 501045 cell
  lid_right_arm, lid_right_ear   face-side lids of the right arm (3 + 1 x M1.4 screws)
  temple_left    hollow left arm: Aurora-Nano-U daughter board, cable exit, one 501045 cell in the ear piece
  lid_left_arm, lid_left_ear     lids of the left arm
Hinges: two knuckles on the front, one on each arm, pinned with an M1.4 x 14 screw that self-taps into the bottom knuckle.

Axes (mm): X across the face, +X is the wearer's LEFT (viewer's right when you look at the wearer).
Y is depth, Y = 0 is the outer front face and +Y points back towards the wearer. Z is up, Z = 0 is the
bottom of the lens lobes.

Every size that depends on a bought part is in P below. Measure the real part with calipers when it
arrives, change the number here, and run `python3 frame.py` again.
"""
import math
import os
import sys

import cadquery as cq

P = dict(
    # ---- front ----
    front_w=152.0,          # overall width of the front
    front_h=48.0,           # overall height of the front (bottom of lobes to brow)
    wall=1.3,               # front shell wall (JLC3DP minimum: 0.8 mm resin, 1.0 mm nylon)
    # birdbath optics, ONE EYE (estimated; seller gives no drawing: measure and update)
    optic_w=42.0, optic_h=36.0, optic_d=22.0,
    optic_cx=31.5,          # half the optical-centre spacing (63 mm IPD module)
    optic_clear=1.0,        # gap around the module, take up with 0.5-1 mm foam tape
    optic_z0=6.0,           # bottom of the optics pocket
    see_w=38.0, see_h=26.0, see_z=21.0,   # see-through window in the front wall (combiner area), centre z
    eye_w=36.0, eye_h=24.0,               # eye window in the back cover
    fpc_chan_h=5.0,         # FPC channel over the optics for the panel flexes
    # cameras (Thundercomm kit modules on flex extensions; estimated: measure)
    cam_pocket=10.0, cam_depth_free=True, cam_cx=64.0, cam_cz=39.0,
    rgb_lens_d=7.0,         # IMX577 12 MP lens hole, wearer's right
    trk_lens_d=6.0,         # OV9282 tracking camera lens hole, wearer's left
    led_d=3.1, led_z=29.0,  # privacy LED (3 mm LED or light pipe) under the RGB camera
    cover_t=1.6,            # back cover thickness
    # ---- hinge ----
    knuckle_d=4.6, knuckle_gap=0.35, hinge_top=44.5, hinge_len=15.0,
    screw_clear=1.6, screw_tap=1.15,      # M1.4: clearance and self-tap holes
    boss_d=4.0,
    # ---- temples ----
    temple_x_out=76.0,      # outer face of the arm
    temple_top=46.0,
    t_right=8.0, h_right=20.0,   # right arm: I/O carrier (55 x 16) + touchpad flex (55 x 12)
    t_left=8.0, h_left=20.0,     # left arm: Aurora-Nano-U daughter board (36 x 13); 8 mm thick for a 5.2 mm cell
    h_end=15.0,             # arm height at the ear bend
    straight_len=106.0,     # hinge axis to the ear bend (typical 100-110 mm; change to fit your head)
    ear_len=60.0, ear_drop_deg=22.0, ear_h=14.0, ear_tip_h=8.0,   # ear piece holds the 501045 cell
    temple_wall=1.2, touch_wall=1.0, lid_t=1.2,
    # bought parts inside the arms
    carrier=(55.0, 16.0), daughter=(36.0, 13.0), touch=(55.0, 12.0),
    cell=(45.0, 10.0, 5.0),   # 501045 LiPo: length, height, thickness (+ 1 mm for the protection board)
    cable_slot=(16.0, 3.6),   # exit to the belt pack in the bottom of each arm: length along the arm, width
)

# Self-contained POC (no belt pack): `FRAME_VARIANT=standalone python3 frame.py out_standalone`.
# Left arm: our compute carrier with the Qualcomm QCS6490 SoM (Lantronix Open-Q 6490CS, 47 x 35 x 2.72 mm) and one
# 3.8 V cell; right arm: I/O carrier + touchpad, Aurora-Nano-U board under the carrier, the display's HDMI board behind.
# Arm sizes are set by the SoM (35 mm) and the carrier around it; the HDMI board size is an estimate (no drawing yet).
STANDALONE = os.environ.get("FRAME_VARIANT") == "standalone"
if STANDALONE:
    P.update(t_left=13.0, h_left=40.0, t_right=12.0, h_right=34.0,
             compute=(56.0, 37.0, 1.0),     # our compute carrier: length, height, thickness
             som=(47.0, 35.0, 2.72),        # Open-Q 6490CS SoM (LGA)
             arm_cell=(28.0, 26.0, 6.0),    # 602628-class LiPo behind the carrier (estimate, ~450 mAh)
             hdmi_board=(30.0, 24.0))       # waveguide's HDMI/AV driver board (estimate)


def rbox(x0, x1, y0, y1, z0, z1, r=0.0, edges="|Y"):
    b = cq.Workplane("XY").box(x1 - x0, y1 - y0, z1 - z0).translate(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))
    if r > 0:
        b = b.edges(edges).fillet(r)
    return b


def xz_rect(cx, cz, w, h, r, y0, y1):
    """A rounded rectangle in the XZ plane extruded along +Y from y0 to y1."""
    return rbox(cx - w / 2, cx + w / 2, y0, y1, cz - h / 2, cz + h / 2, r, "|Y")


# ------------------------------------------------------------------ front
def depth():
    return P["wall"] + P["optic_d"] + P["optic_clear"] + 1.0


def front_outline_solid(y0, y1, xmax=None):
    """Outer profile of the front, extruded between y0 and y1."""
    W, H = P["front_w"], P["front_h"]
    lobe_w, lobe_cx = 66.0, 34.0
    s = None
    for sx in (-1, 1):
        lobe = xz_rect(sx * lobe_cx, (2 + H) / 2, lobe_w, H - 2, 14, y0, y1)  # z 2..48
        end = rbox(sx * (W / 2 - 16), sx * W / 2, y0, y1, 22, H, 4.0) if sx > 0 else rbox(-W / 2, -(W / 2 - 16), y0, y1, 22, H, 4.0)
        s = lobe.union(end) if s is None else s.union(lobe).union(end)
    brow = rbox(-W / 2, W / 2, y0, y1, H - 14, H, 6.0)
    bridge = rbox(-12, 12, y0, y1, 8, H - 6, 3.0)     # fills the gap between the lobes above the nose
    s = s.union(brow).union(bridge)
    # nose arch
    nose = cq.Workplane("XZ").ellipse(9.5, 19.0).extrude(-(y1 - y0) - 2).translate((0, y0 - 1, 0))
    s = s.cut(nose)
    if xmax is not None:
        s = s.intersect(rbox(-xmax, xmax, y0 - 1, y1 + 1, -5, H + 5))
    return s


def hinge_axis(side):
    """(x, y) of the hinge axis. side = +1 left arm, -1 right arm."""
    t = P["t_left"] if side > 0 else P["t_right"]
    xi = P["temple_x_out"] - t
    return side * (xi + P["knuckle_d"] / 2), depth() + P["cover_t"] + P["knuckle_d"] / 2 + 0.2


def knuckle_bands():
    """z ranges of the three knuckles: front top, arm middle, front bottom."""
    top, L, g = P["hinge_top"], P["hinge_len"], P["knuckle_gap"]
    k = (L - 2 * g) / 3
    return (top - k, top), (top - 2 * k - g, top - k - g), (top - L, top - L + k)


def front():
    D = depth()
    outer = front_outline_solid(0, D)
    try:
        outer = outer.faces("<Y").edges().fillet(2.0)
    except Exception:
        pass
    # hollow shell, open to the back (the back cover closes it); keeps the printed front light
    back = outer.faces(">Y").val()      # flat back face at y = D
    w_in = back.outerWire().offset2D(-P["wall"], "arc")[0]
    inner = cq.Workplane("XY").add(cq.Solid.extrudeLinear(cq.Face.makeFromWires(w_in), cq.Vector(0, -(D - P["wall"]), 0)))
    shell = outer.cut(inner)            # inner = the hollow, also used to trim the internal ribs
    rib = 1.2
    ow, oh = P["optic_w"] + 2 * P["optic_clear"], P["optic_h"] + P["optic_clear"]
    z0 = P["optic_z0"]
    cp = P["cam_pocket"]
    for sx in (-1, 1):
        cx = sx * P["optic_cx"]
        ccx = sx * P["cam_cx"]
        # locating ribs: a tube around each optics pocket and each camera pocket
        tube = xz_rect(cx, z0 + oh / 2, ow + 2 * rib, oh + 2 * rib, 3 + rib, 0, D).cut(xz_rect(cx, z0 + oh / 2, ow, oh, 3, -1, D + 1))
        ctube = xz_rect(ccx, P["cam_cz"], cp + 2 * rib, cp + 2 * rib, 1.0 + rib, 0, D).cut(xz_rect(ccx, P["cam_cz"], cp, cp, 1.0, -1, D + 1))
        shell = shell.union(tube.intersect(inner)).union(ctube.intersect(inner))
        # FPC gaps in the tops of the tubes (panel flexes run over the optics to the arms)
        shell = shell.cut(rbox(cx - 12, cx + 12, P["wall"] + 4, D + 1, z0 + oh - 1, z0 + oh + rib + 1, 0))
        shell = shell.cut(rbox(min(ccx - sx * cp, ccx), max(ccx - sx * cp, ccx), P["wall"] + 3, D + 1, P["cam_cz"] - 3, P["cam_cz"] + 3, 0))
        # see-through window in the front wall
        shell = shell.cut(xz_rect(cx, P["see_z"], P["see_w"], P["see_h"], 6, -1, P["wall"] + 0.5))
        lens = P["trk_lens_d"] if sx > 0 else P["rgb_lens_d"]
        shell = shell.cut(cq.Workplane("XZ").center(ccx, P["cam_cz"]).circle(lens / 2).extrude(-4).translate((0, -1, 0)))
    # privacy LED next to the RGB camera (wearer's right = -X)
    shell = shell.cut(cq.Workplane("XZ").center(-P["cam_cx"], P["led_z"]).circle(P["led_d"] / 2).extrude(-(D + 2)).translate((0, -1, 0)))
    # screw bosses for the back cover (solid columns, tap hole from the back)
    for (bx, bz) in cover_screws():
        boss = cq.Workplane("XZ").center(bx, bz).circle(P["boss_d"] / 2).extrude(-(D - P["wall"])).translate((0, P["wall"], 0))
        shell = shell.union(boss)
        shell = shell.cut(cq.Workplane("XZ").center(bx, bz).circle(P["screw_tap"] / 2).extrude(-7).translate((0, D - 7 + 0.01, 0)))
    # hinge knuckles (top and bottom) behind each end piece
    (t0, t1), _, (b0, b1) = knuckle_bands()
    for sx in (-1, 1):
        ax, ay = hinge_axis(sx)
        r = P["knuckle_d"] / 2
        for (z0k, z1k) in ((t0, t1), (b0, b1)):
            lug = rbox(min(ax - sx * r, ax + sx * (r + 1.0)), max(ax - sx * r, ax + sx * (r + 1.0)), D - 0.5, ay, z0k, z1k)
            barrel = cq.Workplane("XY").center(ax, ay).circle(r).extrude(z1k - z0k).translate((0, 0, z0k))
            shell = shell.union(lug).union(barrel)
        hole_top = cq.Workplane("XY").center(ax, ay).circle(P["screw_clear"] / 2).extrude(t1 - t0 + 1).translate((0, 0, t0))
        hole_bot = cq.Workplane("XY").center(ax, ay).circle(P["screw_tap"] / 2).extrude(b1 - b0 + 1).translate((0, 0, b0 - 0.5))
        head = cq.Workplane("XY").center(ax, ay).circle(1.35).extrude(0.6).translate((0, 0, t1 - 0.6))   # countersink for the head
        shell = shell.cut(hole_top).cut(hole_bot).cut(head)
    return shell


def cover_screws():
    return [(0.0, 30.0), (-61.0, 10.5), (61.0, 10.5), (-56.8, 30.0), (56.8, 30.0)]


def back_cover():
    D, t = depth(), P["cover_t"]
    xmax = P["temple_x_out"] - max(P["t_left"], P["t_right"]) - 0.3
    c = front_outline_solid(D, D + t, xmax=xmax)
    for sx in (-1, 1):
        c = c.cut(xz_rect(sx * P["optic_cx"], P["see_z"], P["eye_w"], P["eye_h"], 6, D - 1, D + t + 1))
        # cable notch at the outer edge, lines up with the channel in the front
        c = c.cut(rbox(min(sx * 60, sx * 80), max(sx * 60, sx * 80), D - 1, D + t + 1, 27.5, 45.0, 1.0))
        # nose pad: a sloped block either side of the nose arch
        pad = (cq.Workplane("XY").box(3.0, 7.0, 13.0).edges("|Y").fillet(1.2)
               .rotate((0, 0, 0), (0, 0, 1), -sx * 25).rotate((0, 0, 0), (0, 1, 0), sx * 18)
               .translate((sx * 9.2, D + t + 3.0, 9.0)))
        c = c.union(pad)
    for (bx, bz) in cover_screws():
        c = c.cut(cq.Workplane("XZ").center(bx, bz).circle(P["screw_clear"] / 2).extrude(-(t + 2)).translate((0, D - 1, 0)))
        c = c.cut(cq.Workplane("XZ").center(bx, bz).circle(1.4).extrude(-1.0).translate((0, D + t - 0.6, 0)))
    return c


# ------------------------------------------------------------------ temples
# Each arm is two hollow segments: the straight arm (hinge to the ear bend) and the ear piece, which is bent
# down behind the ear and carries the 501045 cell there (good for balance). Each segment is open on the
# face side and closed by its own flat lid. Segments are drawn in a local frame for the LEFT arm:
#   x = 0 at the arm's inner (face-side) surface, +x outwards to T;  u = distance back from the hinge axis;
#   z = absolute height.  The right arm is the mirror image with its own sizes.

def seg_poly(pts, x0, x1):
    return cq.Workplane("YZ").polyline(pts).close().extrude(x1 - x0).translate((x0, 0, 0))


def seg_offset(pts, d, x0, x1):
    return cq.Workplane("YZ").polyline(pts).close().offset2D(d).extrude(x1 - x0).translate((x0, 0, 0))


def hollow_segment(outer, cavity, T, outer_wall, screws, lid_cuts=()):
    """outer, cavity: (u, z) polygons. Returns dict of solids (local frame): outer, cut (cavity + lid seat),
    bosses, holes (tap holes) and the lid. Kept apart so two segments can be joined before hollowing."""
    w_lid = P["lid_t"]
    outer_s = seg_poly(outer, 0, T)
    try:
        outer_s = outer_s.edges("|X").fillet(2.0)
    except Exception:
        pass
    cut = seg_poly(cavity, -1, T - outer_wall).union(seg_offset(cavity, 0.6, -1, w_lid))
    lid = seg_offset(cavity, 0.6 - 0.15, 0, w_lid)
    bosses, holes = None, None
    for (u, z) in screws:
        boss = cq.Workplane("YZ").center(u, z).circle(P["boss_d"] / 2).extrude(T - outer_wall - w_lid - 0.1 + 0.05).translate((w_lid + 0.1, 0, 0))
        hole = cq.Workplane("YZ").center(u, z).circle(P["screw_tap"] / 2).extrude(4.5).translate((w_lid, 0, 0))
        bosses = boss if bosses is None else bosses.union(boss)
        holes = hole if holes is None else holes.union(hole)
        lid = lid.cut(cq.Workplane("YZ").center(u, z).circle(P["screw_clear"] / 2).extrude(5).translate((-1, 0, 0)))
        lid = lid.cut(cq.Workplane("YZ").center(u, z).circle(1.4).extrude(0.5).translate((-0.01, 0, 0)))   # head recess
    for c in lid_cuts:
        lid = lid.cut(c)
    return dict(outer=outer_s, cut=cut, bosses=bosses, holes=holes, lid=lid)


def arm_layout(side):
    """Positions along the arm (u, mm from the hinge axis) and heights; one place to change the packing."""
    right = side < 0
    T = P["t_right"] if right else P["t_left"]
    H0 = P["h_right"] if right else P["h_left"]
    return dict(T=T, H0=H0, outer_wall=P["touch_wall"] if right else P["temple_wall"],
                board=P["carrier"] if right else P["daughter"],
                board_u=9.5, cav_u0=5.0, slot_u=(66.0, 66.0 + P["cable_slot"][0]),
                tall_end=97.0 if STANDALONE else 84.0, ramp_end=104.0 if STANDALONE else 92.0,
                L=P["straight_len"], h_end=P["h_end"])


def temple(side, with_lid=True):
    """side = -1 right arm, +1 left arm. Returns (body, arm_lid, ear_lid) in the worn position."""
    A = arm_layout(side)
    T, H0, L, he = A["T"], A["H0"], A["L"], A["h_end"]
    zt = P["temple_top"]
    w = P["temple_wall"]
    r = P["knuckle_d"] / 2
    u_front = -r + 0.3                    # the arm's front face stops on the back cover when open
    # ---- straight arm
    outer = [(u_front, zt), (L, zt), (L, zt - he), (A["ramp_end"], zt - he), (A["tall_end"], zt - H0), (u_front + 2, zt - H0), (u_front, zt - H0 + 2)]
    cu0, cu1 = A["cav_u0"], L - 2.5
    cav = [(cu0, zt - w), (cu1, zt - w), (cu1, zt - he + w), (A["ramp_end"] + 0.5, zt - he + w), (A["tall_end"] + 0.5, zt - H0 + w), (cu0, zt - H0 + w)]
    screws = [(cu0 + 1.6, zt - H0 / 2), (A["slot_u"][0] + 7.0, zt - 4.2), (cu1 - 2.6, zt - he / 2)]
    entry = rbox(-2, 3, cu0 - 2, cu0 + 8, zt - H0 + 2.5, zt - 2.5, 0)     # flex entry from the front, through the lid
    st = hollow_segment(outer, cav, T, A["outer_wall"], screws, [entry])

    # ---- ear piece (local u from 0 at the bend), bent down behind the ear
    el, eh, eth = P["ear_len"], P["ear_h"], P["ear_tip_h"]
    eouter = [(-3, 0), (el, -(eh - eth) / 2 - 1.0), (el, -(eh + eth) / 2 - 1.0), (-3, -eh)]
    cl = P["cell"][0]
    c0 = 5.6                       # ear cavity start (clears the arm's lid); front screw, the cell, back screw
    ecav = [(c0, -w), (c0 + 4.6 + cl + 1.2, -w - 0.4), (c0 + 4.6 + cl + 1.2, -eh + w + 0.4), (c0, -eh + w)]
    escr = [(c0 + 2.2, -eh / 2), (c0 + 4.6 + cl + 3.6, -eh / 2 - 0.4)]
    ear = hollow_segment(eouter, ecav, T, P["temple_wall"], escr)
    rot = lambda s: s.rotate((0, 0, 0), (1, 0, 0), -P["ear_drop_deg"]).translate((0, L - 1.0, zt))
    ear = {k: (rot(v) if v is not None else None) for k, v in ear.items()}

    body = st["outer"].union(ear["outer"])
    body = body.cut(st["cut"]).cut(ear["cut"]).union(st["bosses"]).union(ear["bosses"]).cut(st["holes"]).cut(ear["holes"])
    lid, elid = st["lid"], ear["lid"]
    # cable exit to the belt pack, through the bottom wall
    s0, s1 = A["slot_u"]
    body = body.cut(rbox(P["lid_t"] + 0.3, P["lid_t"] + 0.3 + P["cable_slot"][1], s0, s1, zt - H0 - 1, zt - H0 + w + 0.5, 1.2, "|Z"))
    # wire hole from the arm into the ear piece (cell leads)
    body = body.cut(cq.Workplane("XZ").center(P["lid_t"] + 2.6, zt - 4.0).circle(1.4).extrude(-12).translate((0, L - 8, 0)))

    # ---- hinge: middle knuckle on the arm, room for the front's top and bottom knuckles
    (t0, t1), (m0, m1), (b0, b1) = knuckle_bands()
    g = P["knuckle_gap"]
    body = body.cut(rbox(-1, T + 1, u_front - 2, r + 0.45, b0 - g - 0.5, t1 + g + 0.5))
    body = body.cut(cq.Workplane("XY").center(r, 0).circle(r + 0.45).extrude(t1 - b0 + 2 * g + 1).translate((0, 0, b0 - g - 0.5)))
    mid = cq.Workplane("XY").center(r, 0).circle(r).extrude(m1 - m0).translate((0, 0, m0))
    web = rbox(0, 2 * r, 0, r + 1.6, m0, m1)
    body = body.union(mid).union(web)
    body = body.cut(cq.Workplane("XY").center(r, 0).circle(P["screw_clear"] / 2).extrude(m1 - m0 + 2).translate((0, 0, m0 - 1)))

    return [place(s, side) for s in (body, lid, elid)]


def place(s, side):
    """Local arm frame -> worn position."""
    ax, ay = hinge_axis(side)
    T = P["t_right"] if side < 0 else P["t_left"]
    xi = P["temple_x_out"] - T
    s = s.translate((xi, ay, 0))
    if side < 0:
        s = s.mirror("YZ")
    return s


# ------------------------------------------------------------------ dummies for the renders (not printed)
def dummies():
    parts = {}
    o = []
    for sx in (-1, 1):
        cx = sx * P["optic_cx"]
        o.append(xz_rect(cx, P["optic_z0"] + P["optic_clear"] + P["optic_h"] / 2, P["optic_w"], P["optic_h"], 2.5, P["wall"] + 0.5, P["wall"] + 0.5 + P["optic_d"]))
    parts["optics"] = o[0].union(o[1])
    parts["cameras"] = xz_rect(-P["cam_cx"], P["cam_cz"], 8.5, 8.5, 0.5, 1.4, 7.5).union(xz_rect(P["cam_cx"], P["cam_cz"], 8.5, 8.5, 0.5, 1.4, 7.5))
    zt, w = P["temple_top"], P["temple_wall"]
    for side, k in ((-1, "r"), (1, "l")):
        A = arm_layout(side)
        bl, bh = A["board"]
        lt = P["lid_t"]
        if STANDALONE and side > 0:     # left arm: compute carrier + SoM + cell
            cl_, ch_, ct_ = P["compute"]
            u0, z1 = 9.0, zt - w - 0.3
            parts["compute"] = place(rbox(lt + 0.5, lt + 0.5 + ct_, u0, u0 + cl_, z1 - ch_, z1), side)
            sl, sh, st_ = P["som"]
            parts["som"] = place(rbox(lt + 0.5 + ct_, lt + 0.5 + ct_ + st_, u0 + 4.5, u0 + 4.5 + sl, z1 - 1.0 - sh, z1 - 1.0), side)
            al, ah, at = P["arm_cell"]
            parts["arm_cell"] = place(rbox(lt + 0.6, lt + 0.6 + at, u0 + cl_ + 2.0, u0 + cl_ + 2.0 + al, z1 - 6.5 - ah, z1 - 6.5, 0.8, "|Y"), side)
        else:
            parts["board_" + k] = place(rbox(lt + 2.4, lt + 3.2, A["board_u"], A["board_u"] + bl, zt - w - bh - 0.3, zt - w - 0.3), side)
        if STANDALONE and side < 0:     # right arm: Nano-U under the I/O carrier, HDMI board behind
            dl, dh = P["daughter"]
            ztop = zt - w - P["carrier"][1] - 1.5
            parts["board_l"] = place(rbox(lt + 2.4, lt + 3.2, A["board_u"] + 2.0, A["board_u"] + 2.0 + dl, ztop - dh, ztop), side)
            hl, hh = P["hdmi_board"]
            parts["hdmi_board"] = place(rbox(lt + 1.0, lt + 2.6, 66.0, 66.0 + hl, zt - w - 6.5 - hh, zt - w - 6.5), side)
        cl, chh, ct = P["cell"]
        cell = rbox(lt + 0.3, lt + 0.3 + ct, 10.3, 10.3 + cl, -w - chh - 0.6, -w - 0.6, 0.8, "|Y")
        cell = cell.rotate((0, 0, 0), (1, 0, 0), -P["ear_drop_deg"]).translate((0, A["L"] - 1.0, zt))
        parts["cell_" + k] = place(cell, side)
        if side < 0:
            tl, th = P["touch"]
            parts["touchpad"] = place(rbox(A["T"] - P["touch_wall"] - 0.35, A["T"] - P["touch_wall"] - 0.05, A["board_u"], A["board_u"] + tl,
                                           zt - w - th - 2.0, zt - w - 2.0), side)
    return parts


# ------------------------------------------------------------------ build
def all_parts():
    tr, lr, er = temple(-1)
    tl, ll, el = temple(+1)
    return {"front": front(), "back_cover": back_cover(),
            "temple_right": tr, "lid_right_arm": lr, "lid_right_ear": er,
            "temple_left": tl, "lid_left_arm": ll, "lid_left_ear": el}


def print_pose(name, s):
    """Lay each part flat on its largest face (JLC3DP re-orients anyway; this is for home printers)."""
    if name.startswith("temple") or name.startswith("lid"):
        s = s.rotate((0, 0, 0), (0, 1, 0), 90)
    elif name in ("front", "back_cover"):
        s = s.rotate((0, 0, 0), (1, 0, 0), -90 if name == "front" else 90)
    bb = s.val().BoundingBox()
    return s.translate((-bb.xmin, -bb.ymin, -bb.zmin))


def build(out="out"):
    os.makedirs(out, exist_ok=True)
    parts = all_parts()
    dark, grey = cq.Color(0.12, 0.12, 0.13), cq.Color(0.25, 0.25, 0.27)
    asm = cq.Assembly(name="aurora_poc_frame")
    report = []
    for name, s in parts.items():
        v = s.val()
        if not v.isValid():
            print("WARNING: invalid solid", name, file=sys.stderr)
        bb = v.BoundingBox()
        report.append((name, v.Volume() / 1000.0, bb.xlen, bb.ylen, bb.zlen, len(s.solids().vals())))
        asm.add(s, name=name, color=grey if name.startswith("lid") or name == "back_cover" else dark)
        flat = print_pose(name, s)
        cq.exporters.export(flat, f"{out}/{name}.stl", tolerance=0.02, angularTolerance=0.15)
        cq.exporters.export(flat, f"{out}/{name}.step")
        cq.exporters.export(flat, f"{out}/{name}.3mf", tolerance=0.02, angularTolerance=0.15)
        cq.exporters.export(s, f"{out}/assembled/{name}.stl", tolerance=0.05, angularTolerance=0.2) if os.makedirs(f"{out}/assembled", exist_ok=True) is None else None
    for name, s in dummies().items():
        asm.add(s, name="ref_" + name, color=cq.Color(0.2, 0.5, 0.9))
        cq.exporters.export(s, f"{out}/assembled/ref_{name}.stl", tolerance=0.05, angularTolerance=0.2)
    asm.export(f"{out}/aurora_poc_frame_assembly.step")
    with open(f"{out}/parts.csv", "w") as f:
        f.write("part,volume_cm3,size_x_mm,size_y_mm,size_z_mm,solids\n")
        for r in report:
            f.write("%s,%.2f,%.1f,%.1f,%.1f,%d\n" % r)
    for r in report:
        print("%-15s %6.2f cm3  %6.1f x %6.1f x %6.1f mm  solids=%d" % r)


if __name__ == "__main__":
    build(sys.argv[1] if len(sys.argv) > 1 else "out")
