#!/usr/bin/env python3
"""layout/drc_tiles.py CHIP.gds WORKDIR [N]: IHP's main layout rules (layout/drc.sh) on the whole
chip, in N x N tiles (8), because the chip in one piece needs more memory and time than we have.
Every tile takes 25 um of its neighbours along (the longest rule looks 20 um far); marks in that
rim come from the cut and are dropped, the neighbour sees the same place whole. JOBS tiles run at
a time (3); finished tiles are kept in WORKDIR, so it can be stopped and started again. The rules
about how much metal there is need the whole chip: layout/fill.py measures that."""
import collections, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
import klayout.db as db, klayout.rdb as rdb

RIM = 25.0


def marks(gds, report, inner):
    """rule -> places (chip coordinates) of the marks that are not made by the cut"""
    layout = db.Layout(); layout.read(gds); top = layout.cell('g1r1_chip')
    data = rdb.ReportDatabase('r'); data.load(report)
    places = {top.name: [db.DCplxTrans()]}

    def where(name):                                   # all places of a cell in the tile
        if name not in places:
            cell = layout.cell(name); places[name] = []
            for p in cell.each_parent_inst():
                up = layout.cell(p.parent_cell_index())
                for a in p.child_inst().cell_inst.each_cplx_trans():
                    t = a.to_itrans(layout.dbu)
                    places[name] += [w * t for w in where(up.name)]
        return places[name]

    found = collections.defaultdict(set); dropped = 0
    for item in data.each_item():
        rule = data.category_by_id(item.category_id())
        rule = rule.name() + (' (recommended)' if 'recommended' in rule.description else '')
        if rule == 'Seal.n': continue                  # the ring must be unbroken: the cut breaks it, main() checks it
        name = data.cell_by_id(item.cell_id()).name()
        for value in item.each_value():
            shape = value.polygon() or value.box() or value.edge_pair() or value.edge()
            if shape is None: continue
            box = shape if isinstance(shape, db.DBox) else shape.bbox()
            for t in where(name):
                b = t * box
                if b.touches(inner): found[rule].add((round(b.center().x, 2), round(b.center().y, 2), name))
                else: dropped += 1
    return found, dropped


def main():
    chip, work = sys.argv[1:3]; n = int(sys.argv[3]) if len(sys.argv) > 3 else 8
    os.makedirs(work, exist_ok=True); here = os.path.dirname(os.path.abspath(__file__))
    layout = db.Layout(); layout.read(chip); top = max(layout.top_cells(), key=lambda c: c.bbox().area())
    whole = top.dbbox(); inner = {}
    ring = db.Region(top.begin_shapes_rec(layout.layer(39, 0))).merged()
    print('seal ring:', 'none' if not ring.count() else 'unbroken' if ring.count() == 1 and ring.holes().count() == 1 else 'BROKEN')
    for i in range(n * n):
        x, y = divmod(i, n); w, h = whole.width() / n, whole.height() / n
        # the outer edge of the chip is a real edge: nothing is dropped there
        inner[i] = db.DBox(whole.left + x * w, whole.bottom + y * h, whole.left + (x + 1) * w, whole.bottom + (y + 1) * h)
        if not os.path.exists(f'{work}/{i}.gds'):
            cut = layout.clip(top.cell_index(), inner[i].enlarged(RIM, RIM).to_itype(layout.dbu))
            tile = db.Layout(); tile.dbu = layout.dbu; tile.create_cell('g1r1_chip').copy_tree(layout.cell(cut))
            tile.write(f'{work}/{i}.gds')
    layout._destroy()

    def check(i):
        out = f'{work}/{i}'; report = f'{out}/{i}_g1r1_chip_main.lyrdb'
        if not os.path.exists(f'{out}/done'):
            os.makedirs(out, exist_ok=True)
            subprocess.run(['bash', f'{here}/drc.sh', f'{work}/{i}.gds', out, '--no_density', '--disable_extra_rules', '--mp=1'], stdout=subprocess.DEVNULL)
            log = open(f'{out}/{i}_g1r1_chip_main.log', errors='ignore').read()
            if "tables 'main' completed" not in log: raise RuntimeError(f'tile {i} did not finish, see {out}')
            open(f'{out}/done', 'w').close()
        found, dropped = marks(f'{work}/{i}.gds', report, inner[i])
        print(f'tile {i}: {sum(map(len, found.values()))} marks, {dropped} dropped at the cut', dict((k, len(v)) for k, v in found.items()), flush=True)
        return found

    total = collections.defaultdict(set)
    with ThreadPoolExecutor(int(os.environ.get('JOBS', 3))) as pool:
        for found in pool.map(check, map(int, os.environ.get('TILES', ' '.join(map(str, range(n * n)))).split())):
            for rule, places in found.items(): total[rule] |= places
    for rule, places in sorted(total.items()): print(f'{rule:12} {len(places):6}', *sorted(places)[:3])
    hard = {k: v for k, v in total.items() if 'recommended' not in k}
    print('DRC:', sum(map(len, hard.values())), 'violations of', len(hard), 'rules;', sum(map(len, total.values())) - sum(map(len, hard.values())), 'places miss a recommendation')
    return bool(hard)


if __name__ == '__main__': sys.exit(main())
