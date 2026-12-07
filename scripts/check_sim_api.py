#!/usr/bin/env python3
"""Fails if MarrowSim's public API exposes the planet's hidden state (GDD §2 pillar 5, §12.1, M3.1):
Attention and its Tier stay internal to MarrowSim; the app sees only PlanetSigns.
Reads the public symbol graph that `swift package dump-symbol-graph` emits."""
import glob, json, os, re, subprocess, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
PKG = os.path.join(ROOT, 'MarrowSim')
FORBIDDEN = re.compile(r'attention|^tiers?$|intrusionpools', re.I)

out = subprocess.run(['swift', 'package', '--package-path', PKG, 'dump-symbol-graph'],
                     check=True, capture_output=True, text=True).stdout
m = re.search(r'Files written to (\S+)', out)
candidates = [os.path.join(m.group(1), 'MarrowSim.symbols.json')] if m else []
candidates += glob.glob(os.path.join(PKG, '.build', '**', 'symbolgraph', 'MarrowSim.symbols.json'), recursive=True)
path = next((p for p in candidates if os.path.exists(p)), None)
if not path:
    sys.exit(f'MarrowSim.symbols.json not found; swift output was:\n{out}')

symbols = json.load(open(path))['symbols']
public = sorted({'.'.join(s['pathComponents']) for s in symbols if s.get('accessLevel') in ('public', 'open')})
leaks = [p for p in public if any(FORBIDDEN.search(c) for c in p.split('.'))]
has_signs = 'PlanetSigns' in public

print(f'MarrowSim public API: {len(public)} symbols from {os.path.relpath(path, ROOT)}')
for p in leaks:
    print(f'  LEAK  {p}')
if not has_signs:
    print('  MISSING  PlanetSigns is not public')
ok = not leaks and has_signs
print('PLANET API CHECK:', 'PASS (Attention is internal; PlanetSigns is public)' if ok else 'FAIL')
sys.exit(0 if ok else 1)
