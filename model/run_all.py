"""Marrow Station v5 harness: one command runs every profile on every seed, checks the design invariants,
the data schema and the GDD's references to the data, and prints PASS/FAIL.
    python3 model/run_all.py            # writes data/sim-output.txt (quoted verbatim in GDD Appendix A)
Tuning values in data/*.json are starting hypotheses; these invariants are the contract."""
from pathlib import Path
import hashlib, io, json, math, os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.join(HERE, '..'); DATA = os.path.join(ROOT, 'data')
sys.path.insert(0, HERE)
import sim, schema_check
SP = sim.SP; CFG = sim.CFG; TIERS = sim.TIERS
SEEDS = [int(x) for x in os.environ['MS_SEEDS'].split(',')] if os.environ.get('MS_SEEDS') else CFG['seeds']; PROFILES = ["careful", "reference", "greedy", "hide_inside", "sated_farmer", "tapped", "sandbox", "day_ref", "day_idle"]
out = io.StringIO()
def P(*a): print(*a, file=out)

def data_hash():
    h = hashlib.sha1()
    for n in sorted(os.listdir(DATA)):
        if n.endswith('.json'): h.update((Path(DATA)/n).read_bytes())
    return h.hexdigest()[:12]

runs = {(p, sd): sim.run_profile(p, seed=sd) for p in PROFILES for sd in SEEDS}
def nights(p, sd): return runs[(p, sd)].nights
def ti(x): return TIERS.index(x)
def tier_at_dusk(p, sd, c): return sim.tier(nights(p, sd)[c-1]['A'])

P(f"MARROW STATION v5 HARNESS   data sha1 {data_hash()}   seeds {SEEDS}")
P("All numbers below are produced by model/sim.py from data/*.json. Tuning values are hypotheses; the invariants are the contract.")
P("")
P("PROFILE NIGHTS (seed %d)  A=Attention at Dusk, loss=items the dark took / output from Day start to Dawn, held=machine-seconds-equivalent the dark held, m=quota margin" % SEEDS[0])
P(f"{'profile':12} {'N':>2} {'tier':9} {'A':>19} {'peak':8} {'loss%':>6} {'held':>5} {'met':>4} {'m':>6} {'work':>5} {'brown':>5} {'tallowDr':>8} {'burners':>7}")
def rows(p):
    for n in nights(p, SEEDS[0]):
        if p == 'sandbox' and n['c'] <= CFG['cycles']: continue      # cycles 1-5 equal the reference rows
        q = n['quota']; met = ('-' if q is None else ('yes' if q['met'] else 'NO'))
        mg = '' if q is None else f"{(round(q['margin'], 2) or 0.0):+.2f}"
        P(f"{p:12} {n['c']:>2} {n['tier']:9} {n['A']!r:>19} {n['peak']:8} {100*n['lost']/max(1, n['out_cycle']):6.1f} {n['held_sec']:5.0f} {met:>4} {mg:>6} {n['work']:5.2f} {n['brown']:5d} {n['tallow_drills']:8d} {n['burners']:7d}")
for p in ('careful', 'reference', 'greedy', 'hide_inside', 'day_ref', 'day_idle', 'sandbox'): rows(p)
for p in ('sated_farmer', 'tapped'):
    ns = nights(p, SEEDS[0])
    P(f"{p:12} Dusk A by night {[round(n['A']) for n in ns]}, Sated nights {[n['c'] for n in ns if n['sated']] or 'none'}, margins {[round(n['quota']['margin'], 2) for n in ns]}")
P("m for night deliverers = (quota credit delivered + free Stock at the night rate) / quota - 1; for day_ref and day_idle the Stock is read when the Day closes and counts at 1x.")
H = sim.QU['hatch']
P(f"HATCH (data/quotas.json): open {'/'.join(H['openPhases'])}; items delivered in {'/'.join(H['nightPayPhases'])} count x{H['nightPayMult']} toward the quota; {H['itemsPerSec']} items/s.")
P("  profiles: careful, reference, greedy, hide_inside, sated_farmer, tapped, sandbox deliver at Dusk/Night; day_ref and day_idle deliver in the Day only (day_idle also idles night production like careful).")
P("")
ref = nights('reference', SEEDS[0])
P("EFFECTIVE PRODUCTION SECONDS PER CYCLE (reference, seed %d; plates made / nameplate plate rate)" % SEEDS[0])
CS = runs[('reference', SEEDS[0])].cycle_stats
P("  " + "  ".join(f"C{c} {CS[c]['eff']:.0f}s" for c in sorted(CS)) + f"   (cycle length {sim.CYCLE}s, Day {sim.DAY}s)")
P("QUOTAS USED (data/quotas.json): " + "; ".join(f"Q{q['cycle']} " + ", ".join(f"{v} {k}" for k, v in q['items'].items()) for q in sim.QU['quotas']))
P("STARTING STOCK (derived): " + ", ".join(f"{k} {v}" for k, v in sim.starting_stock().items()))
P("GROWTH: expected prune-seconds per seed (day seed found by patrol / night seed found next morning)")
P("  " + "  ".join(f"A{a}: {sim.growth_cost('day', a):.1f}/{sim.growth_cost('night', a):.1f}" for a in (0, 25, 50, 75, 100)))
P("")
P("NIGHT 3 EVENT LOG, greedy, seed %d (t = seconds into Night)" % SEEDS[0])
g3 = nights('greedy', SEEDS[0])[2]
P(f"  Dusk Attention {g3['A']:.1f} ({g3['tier']}), Tension Points {g3['tp']}, peak {g3['peak']}")
for t, m in g3['log']: P(f"  {t:4d}s  {m}")
P(f"  night totals: grazed {g3['grazed']:.0f}, feeders {g3['feeders_eaten']:.0f}, held {g3['held_sec']:.1f}s, Attention at Dawn {g3['A_end']:.1f}, quota met {g3['quota']['met']} (margin {g3['quota']['margin']:+.2f})")
P("")

# ---------------- invariants ----------------
results = []
def inv(code, name, fn):
    bad = []
    for sd in SEEDS:
        try:
            ok, detail = fn(sd)
        except Exception as e:
            ok, detail = False, f"error {e!r}"
        if not ok: bad.append(f"seed {sd}: {detail}")
    ok = not bad
    results.append((code, name, ok, bad))

MULT = sim.QU['hatch']['nightPayMult']
B = {k: [(1+x)*MULT - 1 for x in v] for k, v in CFG['marginBands'].items()}   # v4 bands were physical slack at 1x; night credit counts MULT times
def i1(sd):
    msgs = []
    for p in ('careful', 'reference', 'greedy'):
        lo, hi = B[p]
        for n in nights(p, sd):
            q = n['quota']
            if not q['met'] or not (lo <= q['margin'] <= hi): msgs.append(f"{p} C{n['c']} met={q['met']} margin {q['margin']:+.2f} band [{lo},{hi}]")
    return not msgs, '; '.join(msgs)
inv('I1', 'careful, reference and greedy meet every quota inside their margin bands (slack bands x the night premium)', i1)

def i2(sd):
    gc, cc = tier_at_dusk('greedy', sd, 4), tier_at_dusk('careful', sd, 4)
    g5, c5 = tier_at_dusk('greedy', sd, 5), tier_at_dusk('careful', sd, 5)
    roused = [n['c'] for n in nights('careful', sd) if n['tier'] == 'roused']
    ok = ti(gc) > ti(cc) and g5 == 'roused' and not roused
    return ok, f"Dusk4 greedy {gc} vs careful {cc}; Dusk5 greedy {g5}, careful {c5}; careful Roused nights {roused}"
inv('I2', 'greed gap: greedy a Tier above careful by Dusk 4, Roused by Dusk 5; careful never Roused', i2)

def i3(sd):
    w = runs[('greedy', sd)]; g = nights('greedy', sd); r = nights('reference', sd)
    spots = len(sim.TALLOW_SPOTS); used = g[-1]['tallow_drills']
    bites = g[-1]['brown'] > 0 or g[-1]['starve'] > 0 or g[-1]['held_sec'] > 0
    ok = used == spots and bites and g[-1]['quota']['margin'] <= r[-1]['quota']['margin']
    return ok, f"greedy tallow drills {used}/{spots}, C5 brownout {g[-1]['brown']}s starve {g[-1]['starve']}s held {g[-1]['held_sec']:.1f}s, C5 margin greedy {g[-1]['quota']['margin']:+.2f} vs ref {r[-1]['quota']['margin']:+.2f}"
inv('I3', 'tallow is the designed limit: greedy fills every tallow spot, the cap bites in C5, and greed earns no extra C5 margin', i3)

def i4(sd):
    msgs = []
    cap = sim.B['hab']['tallowCap']
    for p in ('careful', 'reference'):
        for n in nights(p, sd):
            if n['starve'] > 10: msgs.append(f"{p} C{n['c']} burners starved {n['starve']}s")
            peak = runs[(p, sd)].cycle_stats[n['c']]['max_tallow']
            if peak > cap: msgs.append(f"{p} C{n['c']} tallow {peak} above cap {cap}")
    return not msgs, '; '.join(msgs) or 'ok'
inv('I4', 'closed tallow loop: careful/reference burners never starve >10 s a cycle and Stock never exceeds the Hab tallow cap', i4)

def i5(sd):
    h = nights('hide_inside', sd); r = nights('reference', sd); msgs = []
    for c in (3, 4, 5):
        if h[c-1]['A'] < r[c-1]['A']: msgs.append(f"N{c} hider A {h[c-1]['A']:.0f} < ref {r[c-1]['A']:.0f}")
    hl = sum(h[c-1]['lost'] for c in (3, 4, 5)); rl = sum(r[c-1]['lost'] for c in (3, 4, 5))
    if hl < 1.5*rl: msgs.append(f"hider losses N3-5 {hl:.0f} < 1.5x ref {rl:.0f}")
    hm = sum(h[c-1]['quota']['margin'] for c in (3, 4, 5))/3; rm = sum(r[c-1]['quota']['margin'] for c in (3, 4, 5))/3
    missed = any(not h[c-1]['quota']['met'] for c in (3, 4, 5))
    if not (missed or hm <= rm - 0.05): msgs.append(f"hider mean margin {hm:+.2f} not 5pp below ref {rm:+.2f}")
    return not msgs, '; '.join(msgs) or f"losses {hl:.0f} vs {rl:.0f}, margin {hm:+.2f} vs {rm:+.2f}, missed={missed}"
inv('I5', 'hiding Inside is never better than defending (higher Attention, >=1.5x losses, lower margin or a miss)', i5)

def i6(sd):
    f = nights('sated_farmer', sd); r = nights('reference', sd); msgs = []
    if any(n['sated'] for n in f if n['c'] >= 2 and n['lost_consumer'] < 0.2*n['out_night'] and n['sated']): msgs.append('farmer Sated without consumer losses')
    gain = max(f[c]['quota']['margin'] - r[c]['quota']['margin'] for c in range(5))
    if gain > 0.02: msgs.append(f"farmer margin beats reference by {gain:+.2f}")
    if sum(f[c]['A'] for c in range(5)) < sum(r[c]['A'] for c in range(5)) - 5: msgs.append("farmer ends calmer than reference")
    for p in PROFILES:
        sat = [n['c'] for n in nights(p, sd) if n['sated']]
        if any(b - a < sim.EV['sated']['cooldownNights'] for a, b in zip(sat, sat[1:])): msgs.append(f"{p} Sated on nights {sat}")
    return not msgs, '; '.join(msgs) or 'ok'
inv('I6', 'no Sated farming: a dead-end feeding belt never pays (no margin or Attention gain) and Sated respects its cooldown', i6)

def i7(sd):
    # scripted: the quota line is dark-ish and moving; another cargo route has equal flow but is lit. Feeders and Knocking must pick the quota line.
    w = sim.World('reference', seed=sd)
    g = sim.Group({'group': 'probe', 'machines': [], 'cluster': None, 'routes': [
        {'from': [48, 53], 'to': [66, 26], 'cargo': 'quota', 'ends': 'hatch'},
        {'from': [38, 62], 'to': [44, 56], 'cargo': 'plate', 'ends': 'hab'}]}, 1)
    g.online = True; w.groups = [g]; q, pl = g.routes
    q.flow = pl.flow = 4.0; q.severed = [0, 0]
    w.A_dusk = 55; w.cycle_stats[3] = {'out': 0}; w.start_night(3)
    w.fire('feeders', 10, 3, 1.0); fe = w.night['feeders'][-1]['route'] is q if w.night['feeders'] else False
    q.severed = []; pl.lamps = q.lamps
    w.fire('knocking', 20, 3, 1.0); kn = any(rt is q for _, rt in w.night['pending_severs'])
    hits = sum(n['quota_hits'] for p in PROFILES for n in nights(p, sd))
    return fe and kn and hits > 0, f"feeders->quota {fe}, knocking->quota {kn}, quota-line hits across profile runs {hits}"
inv('I7', 'the quota line is a target: Feeders and Knocking prefer it, and profile runs record hits on it', i7)

def i8(sd):
    r = nights('reference', sd); h = nights('hide_inside', sd); msgs = []
    rr = [n['lost']/n['out_cycle'] for n in r if ti(n['tier']) >= 2]
    hh = [n['lost']/n['out_cycle'] for n in h if n['tier'] == 'roused']
    if not rr or max(rr) < 0.03: msgs.append(f"reference Restless+ losses {[round(x*100, 1) for x in rr]}% (<3%)")
    if not hh or max(hh) < 0.08: msgs.append(f"hider Roused losses {[round(x*100, 1) for x in hh]}% (<8%)")
    return not msgs, '; '.join(msgs) or f"ref {[round(x*100, 1) for x in rr]}%, hider {[round(x*100, 1) for x in hh]}%"
inv('I8', 'nights matter: reference loses >=3% of a Restless+ cycle to the dark, a hider >=8% of a Roused cycle', i8)

def i9(sd):
    lo, hi = CFG['workloadBand']; msgs = []
    for n in nights('reference', sd)[2:5]:
        if not lo <= n['work'] <= hi: msgs.append(f"C{n['c']} prune {n['work']:.2f} of Day outside [{lo},{hi}]")
        if n['work'] + n['build'] > 1.0: msgs.append(f"C{n['c']} prune+build {n['work'] + n['build']:.2f} of Day")
    return not msgs, '; '.join(msgs) or ', '.join(f"C{n['c']} prune {n['work']:.2f}+build {n['build']:.2f}" for n in nights('reference', sd)[2:5])
inv('I9', 'pruning is a real but bounded chore for reference in C3-C5, and pruning + building fit inside the Day', i9)

def i10(sd):
    msgs = [f"{p} C{n['c']} brownout {n['brown']}s" for p in ('careful', 'reference') for n in nights(p, sd) if n['brown'] > 0.05*sim.DAY]
    return not msgs, '; '.join(msgs) or 'ok'
inv('I10', 'careful and reference never brown out more than 5% of a Day', i10)

def i11(sd):
    w = runs[('sandbox', sd)]; n = w.nights; msgs = []
    base = [q for q in sim.QU['quotas'] if q['cycle'] == sim.QU['sandbox']['basedOn']][0]['items']
    if len(n) != SP['profiles']['sandbox']['cycles']: msgs.append(f"ran {len(n)} cycles")
    if w.terminated: msgs.append('terminated in sandbox')
    for x in n:
        if x['out_cycle'] <= 0: msgs.append(f"C{x['c']} no output")
        if x['quota_items'] and x['c'] > sim.QU['sandbox']['basedOn']:
            for k, v in x['quota_items'].items():
                if v > base[k]*sim.QU['sandbox']['capMult'] + 10: msgs.append(f"C{x['c']} quota {k} {v} above cap")
    return not msgs, '; '.join(msgs) or f"10 cycles, last quota {n[-1]['quota_items']}, met {[x['quota']['met'] if x['quota'] else None for x in n[5:]]}"
inv('I11', 'the sandbox runs 10 cycles without softlock or termination, with capped quotas and output every cycle', i11)

def i12(sd):
    # anti-softlock from an empty Stock: the fabricator alone must afford drill + smelter + kiln + assembler within one Day
    fab = sim.B['hab']['fabricator']; stock = {k: 0.0 for k in fab['floors']}; need = ['drill', 'smelter', 'kiln', 'assembler']; t = 0
    while need and t < sim.DAY:
        c = {sim.CK[k]: v for k, v in sim.B[need[0]]['cost'].items()}
        if all(stock[k] >= v for k, v in c.items()):
            for k, v in c.items(): stock[k] -= v
            need.pop(0); continue
        for k, f in fab['floors'].items():
            if stock[k] < f: stock[k] += fab['perSec']
        t += 1
    return not need, f"recovered in {t}s" if not need else f"still missing {need} after a Day"
inv('I12', 'no economic softlock: an empty Stock can rebuild drill, smelter, kiln and assembler within one Day', i12)

def i13(sd):
    msgs = []
    for p in PROFILES:
        n1 = nights(p, sd)[0]
        piece = sim.DIR['night1']['setPiece']
        profile = SP['profiles'][p]
        eligible = profile['night'] == 'hide' or profile.get('night1InHabLight', False)
        if n1['setpiece'] != (piece['atSec'] if eligible else None) or n1['events'].count(piece['event']) != int(eligible):
            msgs.append(f"{p} N1 set piece at {n1['setpiece']}")
        allowed = sim.DIR['night1']['minors'] + [sim.DIR['night1']['peak'], piece['event']]
        if n1['lost'] > 0 or any(e not in allowed for e in n1['events']): msgs.append(f"{p} N1 {n1['events']} lost {n1['lost']:.0f}")
        seen = [n['c'] for n in nights(p, sd) if n['peak'] == 'visitor' or n['glimpse']]
        if not seen or seen[0] > sim.DIR['glimpseIfNoVisitorByNight']: msgs.append(f"{p} first Visitor/glimpse night {seen[:1]}")
    return not msgs, '; '.join(msgs) or 'ok'
inv('I13', 'Night 1 is gentle (scripted events, no losses) and every profile meets the Visitor or its glimpse by Night 4', i13)

def i14(sd):
    t = nights('tapped', sd); r = nights('reference', sd)
    ok = all(n['quota']['met'] for n in t) and t[3]['A'] >= r[3]['A'] + 10
    return ok, f"tapped quotas met {[n['quota']['met'] for n in t]}, Dusk4 A tapped {t[3]['A']:.0f} vs ref {r[3]['A']:.0f}"
inv('I14', 'the Gland tap is a real bargain: tapped reference still meets quotas but runs >=10 Attention hotter by Dusk 4', i14)

def i15(sd):
    r = nights('reference', sd); d = nights('day_ref', sd); msgs = []
    for a, b in zip(r, d):
        gap = a['quota']['margin'] - b['quota']['margin']
        if gap < 0.5: msgs.append(f"C{a['c']} night {a['quota']['margin']:+.2f} vs day {b['quota']['margin']:+.2f}")
    return not msgs, '; '.join(msgs) or 'night delivery leaves >=0.5 more slack every cycle (min gap %.2f)' % min(a['quota']['margin'] - b['quota']['margin'] for a, b in zip(r, d))
inv('I15', 'night delivery is clearly the better strategy: reference ends every cycle >=0.5 quota-units of slack above a Day-only deliverer', i15)

def i16(sd):
    d = nights('day_ref', sd); msgs = []
    for n in d:
        q = n['quota']
        if not q['met']: msgs.append(f"C{n['c']} missed ({q['margin']:+.2f})")
        elif q['margin'] > 0.35: msgs.append(f"C{n['c']} margin {q['margin']:+.2f} is not thin")
    return not msgs, '; '.join(msgs) or 'meets every quota, margins ' + ', '.join(f"{n['quota']['margin']:+.2f}" for n in d)
inv('I16', 'a Day-only deliverer who keeps production running can still meet every quota, but never comfortably (margin <= 0.35)', i16)

def i17(sd):
    t = nights('day_idle', sd); misses = [n['c'] for n in t if not n['quota']['met']]
    return bool(misses) and not runs[('day_idle', sd)].terminated, f"turtle (Day delivery + idle night production) misses quota in {misses or 'none'}, terminated={runs[('day_idle', sd)].terminated}"
inv('I17', 'the night cannot be skipped entirely: Day delivery with production idled at night misses a quota (without terminating inside the MVP)', i17)

errs = schema_check.check()
results.append(('S1', 'data schema, enums and cross-references', not errs, errs))

P("INVARIANTS (each must hold on every seed)")
for code, name, ok, bad in results:
    P(f"  {code:4} {'PASS' if ok else 'FAIL'}  {name}")
    for b in bad[:6]: P(f"         {b}")
nfail = sum(1 for r in results if not r[2])
P(f"RESULT: {len(results) - nfail}/{len(results)} PASS" + ("" if nfail == 0 else f", {nfail} FAIL"))
text = out.getvalue()
if not os.environ.get('MS_SEEDS'): (Path(DATA)/'sim-output.txt').write_text(text)   # MS_SEEDS=1,2,3 = robustness sweep, no file write
print(text, end='')

# ---------------- doc checks (not part of sim-output.txt, so Appendix A can quote it) ----------------
def doc_checks(path):
    if not os.path.exists(path): return [('D0', f'{os.path.basename(path)} exists', False, ['missing'])]
    doc = Path(path).read_text(); res = []
    files = {n[:-5]: sim.load(n) for n in os.listdir(DATA) if n.endswith('.json')}
    def resolve(ref):
        parts = ref.split('.'); node = files.get(parts[0])
        if node is None: return None
        for p in parts[1:]:
            if '#' in p:
                key, ident = p.split('#')
                lst = node.get(key) if key else node
                node = next((x for x in lst if x.get('id') == ident or str(x.get('cycle')) == ident), None) if isinstance(lst, list) else None
            elif isinstance(node, dict) and p in node: node = node[p]
            elif isinstance(node, list) and p.isdigit() and int(p) < len(node): node = node[int(p)]
            else: return None
            if node is None: return None
        return node
    refs = sorted(set(re.findall(r'\[\[([^\]]+)\]\]', re.sub(r'`[^`\n]*`', '', doc))))  # inline code is prose about the syntax, not a ref
    bad = [r for r in refs if resolve(r) is None]
    res.append(('D1', f'every [[data.path]] in the GDD resolves ({len(refs)} refs)', not bad, bad))
    m = re.search(r'<!-- APPENDIX-A-BEGIN -->\n```text\n(.*?)```\n<!-- APPENDIX-A-END -->', doc, re.S)
    with open(os.path.join(DATA, 'sim-output.txt')) as canonical:
        same = bool(m) and m.group(1) == canonical.read()
    res.append(('D2', 'Appendix A is byte-identical to data/sim-output.txt', same, [] if same else ['stale or missing; paste data/sim-output.txt between the markers']))
    if not os.environ.get('MS_SEEDS'):
        with open(os.path.join(DATA, 'doc-refs.txt'), 'w') as f:
            for r in refs: f.write(f"[[{r}]] = {json.dumps(resolve(r))}\n")
    return res
doc = os.path.join(ROOT, 'docs', 'gdd-v5.md')
dres = doc_checks(doc)
print("DOC CHECKS (gdd-v5.md; reference values listed in data/doc-refs.txt)")
for code, name, ok, bad in dres:
    print(f"  {code:4} {'PASS' if ok else 'FAIL'}  {name}")
    for b in bad[:8]: print(f"         {b}")
allok = nfail == 0 and all(r[2] for r in dres)
if __name__ == '__main__' and not os.environ.get('MS_SEEDS'):
    import unittest
    suite = unittest.defaultTestLoader.discover(HERE, pattern='test_*.py')
    regressions = unittest.TextTestRunner(stream=sys.stdout).run(suite)
    allok = allok and regressions.wasSuccessful()
print("OVERALL:", "PASS" if allok else "FAIL")
if __name__ == '__main__': sys.exit(0 if allok else 1)
