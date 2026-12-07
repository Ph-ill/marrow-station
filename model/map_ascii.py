# Renders data/map.json as a 12x12 overview (one cell = 8x8 tiles) for GDD App. B. Zone letter = zone covering the cell centre.
import json, os
M = json.load(open(os.path.join(os.path.dirname(__file__), '..', 'data', 'map.json')))
W, H = M['size']; C = 8
LET = {'ribs': 'R', 'deep_rim': 'D', 'weeping': 'W', 'fat_fields': 'F', 'core': '.', 'shallows_a': 'S', 'shallows_b': 'S'}
def inside(x, y, r): return r[0] <= x < r[0]+r[2] and r[1] <= y < r[1]+r[3]
grid = []
for cy in range(H//C):
    row = []
    for cx in range(W//C):
        x, y = cx*C + C//2, cy*C + C//2; ch = '.'
        for z in M['zones']:
            if inside(x, y, z['rect']): ch = LET.get(z['id'], '?')
        for z in M['impassable']:
            if inside(x, y, z['rect']): ch = '#'
        row.append(ch)
    grid.append(row)
marks = {}
def put(pos, ch): marks.setdefault((pos[1]//C, pos[0]//C), []).append(ch)
A = M['anchors']
for k, ch in (('hab', 'H'), ('hatchA', 'A'), ('hatchB', 'B'), ('gland', 'G')):
    v = A[k]; put(v['pos'] if isinstance(v, dict) else v, ch)
SP = {'ferrite_ore': 'f', 'calcite': 'c', 'tallow': 'T'}
for s in M['spots']: put(s['pos'], SP[s['resource']])
for w in M['wrecks']: put(w['pos'], 'w')
for l in M['logs']: put(l['pos'], 'l')
print("x->  " + "".join(f"{cx*C:<5}" for cx in range(W//C)))
for cy, row in enumerate(grid):
    line = f"y{cy*C:<3} "
    for cx, ch in enumerate(row):
        m = marks.get((cy, cx), [])
        s = ch + "".join(sorted(set(m), key=m.index))
        line += f"{s:<5}"
    print(line.rstrip())
print("Legend: R Ribs, D Deep rim, W Weeping, F Fat fields, S Shallows, . core/open, # impassable; H Hab, A/B Hatches, G Gland, f ferrite, c calcite, T tallow, w wreck, l log")
