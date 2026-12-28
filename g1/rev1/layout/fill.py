#!/usr/bin/env python3
"""layout/fill.py IN.gds [OUT.gds]: how much of every layer is covered, and the dummy metal that
IHP wants where it is too little: 35 to 60 % of Metal1-5 and 25 to 70 % of TopMetal1-2 over the
whole chip, 25 to 75 % in every window of 800 x 800 um; Activ (transistor areas) 35 to 55 %. Pieces of 1 to 5 um that touch nothing,
0.42 um from everything on their layer (3 um, and 5 um big, on the thick layers). IHP's own fill
macros keep the squares 1.5 to 2 um apart and stay far below 35 % between our wires.
Works tile by tile in parallel; needs the Python package klayout."""
import multiprocessing as mp, os, sys, tempfile
import klayout.db as db

# name: GDS layer, sizes of the squares, distance to each other and to wires, target share
METAL = {'Activ': (1, (3.4, 2.0, 1.0), .42, .42), 'Metal1': (8, (2.4, 1.0), .42, .42), 'Metal2': (10, (4.0, 2.0, 1.0), .42, .55), 'Metal3': (30, (4.0, 2.0, 1.0), .42, .50),
         'Metal4': (50, (4.0, 2.0, 1.0), .42, .42), 'Metal5': (67, (4.0, 2.0, 1.0), .42, .42),
         'TopMetal1': (126, (5.0,), 3.0, .40), 'TopMetal2': (134, (5.0,), 3.0, .40)}
OTHER = {'GatPoly': 5}
TILE = 100.0                                           # um; windows of 800 um are made of these
TRANS, NOFILL = (26, 0), (160, 0)


def shapes(layer, datatype, box):
    i = L.find_layer(layer, datatype)
    return db.Region() if i is None else db.Region(db.RecursiveShapeIterator(L, TOP, i, box, False))


def tile(job):
    """share of every layer in one tile, before and after the fill, and the squares to add"""
    box = db.Box(*job); area = box.area(); share = {}; squares = {}; pieces = {n: [] for n in METAL}
    for name, layer in OTHER.items():
        r = shapes(layer, 0, box) + shapes(layer, 22, box)
        share[name] = ((r & db.Region(box)).area() / area,) * 2
    u = lambda v: round(v / L.dbu)
    for name, (layer, sizes, gap, target) in METAL.items():
        near = box.enlarged(u(gap) + 10, u(gap) + 10)
        old = (shapes(layer, 0, near) + shapes(layer, 22, near)).merged()
        have = (old & db.Region(box)).area() / area
        more = 0.0; squares[name] = []
        if FILL:
            keep = shapes(*TRANS, box.enlarged(1000, 1000)).sized(u(1.0)) + shapes(layer, 23, box) + shapes(layer, 24, box) + shapes(*NOFILL, box)
            if name == 'Activ':                        # as IHP's own macro: away from gates, contacts, well edges
                b = box.enlarged(2000, 2000)
                keep += shapes(5, 0, b).sized(u(1.1)) + shapes(6, 0, b).sized(u(1.1))
                for well, d in ((31, 0), 1.0), ((32, 0), 1.0), ((46, 21), 1.5):
                    r = shapes(*well, b).merged(); keep += r.sized(u(d)) - r.sized(-u(d))
            free = (db.Region(box.enlarged(-u(gap / 2), -u(gap / 2))) & INSIDE) - old.sized(u(gap)) - keep
            for size in sizes:
                missing = target - have - more
                if missing <= 0.002: break
                s, step = u(size), u(size + gap)
                # a wider grid when less is wanted than fits
                full = free.sized(-s // 2 + 1).sized(s // 2 - 1).area() / area * (s / step) ** 2
                if full > missing > 0: step = max(step, round(s * (free.area() / area / missing) ** .5))
                scratch = db.Layout(); scratch.dbu = L.dbu
                top = scratch.create_cell('T'); c = scratch.create_cell('F')
                c.shapes(scratch.layer(1, 0)).insert(db.Box(0, 0, s, s))
                left = db.Region()
                free.fill(top, c.cell_index(), db.Box(0, 0, step, step), None, left, db.Vector(), left) if step == s else \
                    free.sized(0).fill(top, c.cell_index(), db.Box(0, 0, s, s), db.Vector(step, 0), db.Vector(0, step), None, left, db.Vector(), left)
                got = db.Region(top.begin_shapes_rec(scratch.layer(1, 0)))
                squares[name] += [(size, b.left, b.bottom) for b in (p.bbox() for p in got.each())]
                more += got.count() * s * s / area
                free -= got.sized(u(gap))
            if gap < 1 and name != 'Activ' and target - have - more > 0.002:
                # what is left between the wires: any shape at least 1 um wide, cut into pieces of 5 um
                lines = db.Region(); b = box; step = u(5.0)
                for x in range(b.left, b.right, step): lines.insert(db.Box(x, b.bottom, x + u(gap), b.top))
                for y in range(b.bottom, b.top, step): lines.insert(db.Box(b.left, y, b.right, y + u(gap)))
                rest = (free - lines).sized(-u(.5)).sized(u(.5)).merged()
                for check in (rest.space_check(u(gap)), rest.notch_check(u(gap)), rest.width_check(u(1.0))):
                    rest -= rest.interacting(check.polygons())
                for q in rest.each():
                    if more >= target - have: break
                    pieces[name].append([(a.x, a.y) for a in q.each_point_hull()] if not q.holes() else [])
                    if pieces[name][-1]: more += q.area() / area
        share[name] = (have, have + more)
    return job, share, squares, pieces


def main():
    global L, TOP, FILL, INSIDE
    FILL = len(sys.argv) > 2
    L = db.Layout(); L.read(sys.argv[1]); TOP = max(L.top_cells(), key=lambda c: c.bbox().area())
    seal = shapes(39, 0, TOP.bbox()).merged()             # nothing outside the seal ring
    INSIDE = seal.holes().sized(round(-1 / L.dbu)) if seal.count() else db.Region(TOP.bbox())
    bb = TOP.bbox() if not seal.count() else seal.bbox(); step = round(TILE / L.dbu)
    nx, ny = (max(1, round(v / step)) for v in (bb.width(), bb.height()))
    xs = [bb.left + bb.width() * i // nx for i in range(nx + 1)]; ys = [bb.bottom + bb.height() * i // ny for i in range(ny + 1)]
    jobs = [(xs[i], ys[j], xs[i + 1], ys[j + 1]) for i in range(nx) for j in range(ny)]
    with mp.get_context('fork').Pool(int(os.environ.get('JOBS', 3))) as pool:
        done = []                                       # the workers share the layout in memory
        for n, d in enumerate(pool.imap(tile, jobs, chunksize=8)):
            done.append(d)
            if n % 200 == 199: print(n + 1, "of", len(jobs), "tiles", file=sys.stderr, flush=True)
    total = bb.area(); w = 8; bad = 0
    for name in list(OTHER) + list(METAL):
        line = f'{name:10}'
        for k in (0, 1) if FILL else (0,):
            all_ = sum(s[name][k] * db.Box(*j).area() for j, s, *_ in done) / total
            grid = [[done[i * ny + j][1][name][k] for j in range(ny)] for i in range(nx)]
            win = [sum(grid[a][b] for a in range(i, i + w) for b in range(j, j + w)) / w ** 2 for i in range(nx - w + 1) for j in range(ny - w + 1)] or [all_]
            line += f'{"  after:" if k else "  covered"} {100 * all_:5.1f} %, windows {100 * min(win):5.1f} to {100 * max(win):5.1f} %'
        print(line)
    if FILL:
        cells = {}; n = 0
        for _, _, squares, pieces in done:
            for name, sq in squares.items():
                for size, x, y in sq:
                    if (name, size) not in cells:
                        c = L.create_cell(f'fill_{name}_{size:g}'); s = round(size / L.dbu)
                        c.shapes(L.layer(METAL[name][0], 22)).insert(db.Box(0, 0, s, s)); cells[name, size] = c.cell_index()
                    TOP.insert(db.CellInstArray(cells[name, size], db.Trans(x, y))); n += 1
            for name, ps in pieces.items():
                into = TOP.shapes(L.layer(METAL[name][0], 22))
                for q in ps:
                    if q: into.insert(db.Polygon([db.Point(*a) for a in q])); n += 1
        L.write(sys.argv[2]); print(n, 'pieces added')


main()
