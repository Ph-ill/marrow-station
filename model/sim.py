"""Marrow Station MVP simulation harness (v5).
1-second steps, rate-based belts. Reads only gdd/data/*.json. Models construction (sequential queue, Stock-gated),
power + burners fed from Hab Stock tallow, tallow drills into Stock (blocked at the Hab tallow cap), production,
assembler roles, Port -> Hatch delivery (open all day, Dusk and Night pay nightPayMult; profiles pick a delivery window), Attention, the Night Director and the 5 MVP events, lamp severing and
cascades, player night behaviour (defend / hide), Sated, growth/pruning workload and quotas.
Every number used comes from the data files or data/sim_profiles.json (behaviour assumptions)."""
from collections import Counter
import json, math, os, random, statistics

DATA = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'data')
def load(n):
    with open(os.path.join(DATA, n)) as f: return json.load(f)
B = {b['id']: b for b in load('buildings.json')['buildings']}
BR = load('buildings.json')['rules']
MAP = load('map.json'); EV = load('events.json'); QU = load('quotas.json'); SP = load('sim_profiles.json')
CFG = SP['sim']; EVD = {e['id']: e for e in EV['events']}
ATT = EV['attention']; DIR = EV['director']
TIERS = ['dormant', 'stirring', 'restless', 'roused']
PHASE_T = []; _t = 0
for _p in EV['cycle']['phases']: PHASE_T.append((_p['id'], _t, _t + _p['sec'])); _t += _p['sec']
CYCLE = _t; T_DUSK, T_NIGHT, T_DAWN = [a for n, a, b in PHASE_T][1:]; DAY = T_DUSK
SPOTS = {s['id']: s for s in MAP['spots']}
TALLOW_SPOTS = [s['id'] for s in MAP['spots'] if s['resource'] == 'tallow']
HABC = CFG['lighting']['habCentre']; INLET = MAP['anchors']['hab']['tallowInlet']
DARK_ZONES = {z['id'] for z in MAP['zones'] if z['ambientDay'] < 0.15}

# rates, power and noise straight from buildings.json
RC = {r['id']: r for r in load('buildings.json')['recipes']}
DRATE = B['drill']['rate']
SM_IN = RC['ferrite_plate']['in']['ferrite_ore']/RC['ferrite_plate']['sec']          # ore/s per smelter (= plates/s)
PW = {k: B[k]['power'] for k in ('drill', 'smelter', 'kiln', 'assembler', 'lamp', 'hab')}
NZ = {k: B[k]['noise'] for k in ('drill', 'smelter', 'kiln', 'assembler', 'tallow_burner')}
BURN_PU = -B['tallow_burner']['power']; BURN_FUEL = B['tallow_burner']['fuelPerSecAtFullLoad']
C7_TALLOW_PER_ASM = RC['component7']['in']['tallow']/RC['component7']['sec']
_bp = [x for x in MAP['prebuilt'] if x['id'] == 'belt_path' and x['cargo'] == 'tallow'][0]
CK = {'P': 'plate', 'G': 'gear', 'L': 'lime', 'W': 'wire'}
def phase_of(tc):
    for name, a, b in PHASE_T:
        if a <= tc < b: return name
def tier(a):
    th = ATT['tiers']; return [t for t in TIERS if a >= th[t]][-1]
def rlen(a, b): return math.ceil(CFG['routeLengthFactor'] * (abs(a[0]-b[0]) + abs(a[1]-b[1])))
PRE_TALLOW_LEN = rlen(_bp['from'], _bp['to'])
def zone_of(p):
    z = 'open'
    for zz in MAP['zones']:
        x, y, w, h = zz['rect']
        if x <= p[0] < x+w and y <= p[1] < y+h: z = zz['id']
    return z
def far(p): return p is not None and math.dist(p, HABC) > CFG['lighting']['habRadiusNoLight']
def cost_of(bid, n=1):
    return {k: v*n for k, v in B[bid].get('cost', {}).items()}
def addc(a, b):
    for k, v in b.items(): a[k] = a.get(k, 0) + v
    return a

# ---------------- growth workload table (stage-aware Monte-Carlo, same formula as growth.py) ----------------
GR = EV['growth']
def _seed_cost(p0, A, L, N, age, rnd):
    g = {(0, 0): 0}
    for t in range(age):
        p = p0 * L * (1 + A/100) * N
        new = [n for (x, y) in list(g) for n in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)) if n not in g and rnd.random() < p]
        for n in new: g[n] = t
    c = 0.0
    for born in g.values():
        a = age - born
        f2v = GR['stageSec']['fuzzToVein']; v2m = f2v + GR['stageSec']['veinToMass']
        c += GR['pruneSec']['fuzz'] if a < f2v else (GR['pruneSec']['vein'] if a < v2m else GR['pruneSec']['mass'])
    return c
_GT = {}
def night_seed_age(rnd):
    """Age of a seed found at the next Day. It may have been planted any second of Dusk, Night or Dawn, so the draw includes a just-planted fuzz."""
    return rnd.randint(0, CYCLE - T_DUSK)

def growth_cost(kind, A):
    """Expected prune-seconds for one seed. kind 'day': found by a patrol every N s in Dim; 'night': found at the next Day start, aged in Dark x night factor."""
    key = (kind, int(round(A/25))*25)
    if key not in _GT:
        rnd = random.Random(11); vals = []
        for i in range(150):
            if kind == 'day': vals.append(_seed_cost(GR['p0'], key[1], GR['lightMult']['dim'], 1.0, rnd.randint(0, CFG['patrol']['dayPatrolEverySec']), rnd))
            else: vals.append(_seed_cost(GR['p0'], key[1], GR['lightMult']['dark'], GR['nightMult'], night_seed_age(rnd), rnd))
        _GT[key] = statistics.mean(vals)
    return _GT[key]

# ---------------- base description ----------------
class Route:
    def __init__(s, name, a, b, cargo, ends, group, unlit=False, length=None, coverage=1.0, needs_light=None):
        s.name, s.cargo, s.ends, s.group = name, cargo, ends, group
        s.len = length if length is not None else rlen(a, b)
        mid = ((a[0]+b[0])/2, (a[1]+b[1])/2) if a else HABC
        s.dark_zone = zone_of(mid) in DARK_ZONES
        need = (far(a) or far(b) or far(mid)) if needs_light is None else needs_light
        lit_needed = (not unlit) and need
        s.hab_lit = not need          # inside the Hab's own exterior light: never dark
        cov = 1.0 if cargo in (None, 'quota') else coverage
        s.lamps = math.ceil(s.len * cov / CFG['lighting']['lampEveryRouteTiles']) if lit_needed else 0
        s.masts = 0 if unlit else (math.ceil(s.len / CFG['lighting']['mastEveryRouteTiles']) if lit_needed else 0)
        s.severed = []      # sever times (unrepaired)
        s.off_until = []    # temporary Flicker offs
        s.active = True
        s.manifest = Counter()
        s.flow = 0.0
        s.remaining = 0.0
        s.buffered = 0.0

    def dispatch(s, item, amount):
        s.manifest[item] += amount
        s.flow += amount
        s.remaining += amount

    def arrived(s, amount):
        # The rate model mixes simultaneous shipments uniformly on this belt.
        return amount * (s.remaining / s.flow) if s.flow else 0.0

    def clear(s):
        s.manifest.clear()
        s.flow = s.remaining = 0.0

    def lamps_on(s, t):
        s.off_until = [x for x in s.off_until if x > t]
        return max(0, s.lamps - len(s.severed) - len(s.off_until))
    def dark_tiles(s, t, r):
        if s.hab_lit: return 0.0
        cov = CFG['lighting']['lampEveryRouteTiles'] * s.lamps_on(t) * r
        return max(0.0, s.len - cov)

class Group:
    def __init__(s, spec, cycle, coverage=1.0):
        s.name = spec['group']; s.cycle = cycle; s.online = False
        s.drills = []; s.smelters = s.kilns = 0; s.asm = []; s.routes = []; s.cost = {}; s.time = 0.0
        s.products = Counter()    # completed products on their way back to Stock next tick
        s.shared = spec.get('sharesRoutesWith')
        s.cluster = spec.get('cluster'); s.abandon = spec.get('abandon', []); n_mach = 0
        for typ, n, recipe, spots in spec['machines']:
            n_mach += n; addc(s.cost, cost_of(typ, n)); s.time += B[typ]['buildSec'] * n
            if typ == 'drill':
                for sid in spots:
                    sp = SPOTS[sid]; s.drills.append({'res': sp['resource'], 'left': sp['perTile']*4, 'spot': sid})
            elif typ == 'smelter': s.smelters += n
            elif typ == 'kiln': s.kilns += n
            elif typ == 'assembler': s.asm += [recipe]*n
        belts = 0
        for i, r in enumerate(spec['routes']):
            rt = Route(f"{s.name}.{i}", r['from'], r['to'], r['cargo'], r['ends'], s, unlit=spec.get('unlit', False), coverage=coverage)
            s.routes.append(rt); belts += rt.len
        for resource in {d['res'] for d in s.drills}:
            drills = [d for d in s.drills if d['res'] == resource]
            belts_in = [rt for rt in s.routes if rt.cargo == resource]
            for drill, route in zip(drills, belts_in):
                drill['route'] = route
        belts += CFG['beltsPerMachine'] * n_mach
        lamps = sum(r.lamps for r in s.routes); masts = sum(r.masts for r in s.routes)
        s.cluster_route = None; s.ideal_cluster_lamps = 0; s.working = 0.0
        if far(s.cluster) and n_mach:
            s.ideal_cluster_lamps = math.ceil(n_mach / CFG['lighting']['lampsPerMachines'])
            cl = math.ceil(s.ideal_cluster_lamps * coverage)
            s.routes.append(Route(f"{s.name}.cluster", None, None, None, 'machine', s, length=cl*CFG['lighting']['lampEveryRouteTiles'], needs_light=True))
            s.routes[-1].lamps = cl; s.routes[-1].masts = 0; s.routes[-1].dark_zone = zone_of(s.cluster) in DARK_ZONES
            s.cluster_route = s.routes[-1]
            lamps += cl; masts += math.ceil(n_mach / CFG['lighting']['mastsPerMachines'])
        s.lights = spec.get('lights')
        if s.lights == 'prebuilt_tallow_belt':
            pre = MAP['prebuilt']; bp = [x for x in pre if x['id'] == 'belt_path' and x['cargo'] == 'tallow'][0]
            n = math.ceil(rlen(bp['from'], bp['to']) * coverage / CFG['lighting']['lampEveryRouteTiles'])
            lamps += n; s.time += CFG['groupOverheadSec']; s.light_n = n
        und = spec.get('underpasses', 0)
        addc(s.cost, cost_of('belt', belts)); addc(s.cost, cost_of('lamp', lamps)); addc(s.cost, cost_of('power_mast', masts))
        addc(s.cost, cost_of('underpass_pair', und))
        s.time += belts*B['belt']['buildSec'] + (lamps+masts)*B['lamp']['buildSec'] + und*B['underpass_pair']['buildSec']
        s.time += sum(r.len for r in s.routes if r.cargo) / CFG['walkTilesPerSec'] + CFG['groupOverheadSec']
        s.n_lamps, s.n_masts, s.n_belts = lamps, masts, belts
    def light_frac(s, t, r):
        if not s.cluster_route: return 1.0
        return min(1.0, s.cluster_route.lamps_on(t) * r / s.ideal_cluster_lamps)
    def power(s):
        return PW['drill']*len(s.drills) + PW['smelter']*s.smelters + PW['kiln']*s.kilns + PW['assembler']*len(s.asm)

def power_group(world, cycle, groups_planned, tag=''):
    """Burners and tallow drills so planned demand <= supply and tallow supply >= use + allowance (capped by tallow spots)."""
    spec = {'group': f'power_{tag}c{cycle}', 'machines': [], 'routes': [], 'cluster': None}
    g = Group(spec, cycle); g.burners = 0
    lamps = world.total_lamps() + sum(x.n_lamps for x in groups_planned)
    mach = world.total_machine_power() + sum(x.power() for x in groups_planned)
    c7 = world.count_role('c7') + sum(x.asm.count('c7') for x in groups_planned)
    queued = [j for j in world.queue_groups() if isinstance(j, Group)]
    burners = world.burners + getattr(world, '_pending_burners', 0) + sum(getattr(j, 'burners', 0) for j in queued)
    ta = world.tallow_drills() + sum(1 for x in list(groups_planned) + queued for d in x.drills if d['res'] == 'tallow')
    new_ta = []
    def ta_lamps(sid):
        return Route('tmp', SPOTS[sid]['pos'], INLET, 'tallow', 'hab', g, coverage=world.P.get('lampCoverage', 1.0)).lamps
    while True:
        demand = PW['hab'] + PW['lamp']*lamps + mach + sum(PW['drill'] + PW['lamp']*ta_lamps(x) for x in new_ta)
        need_b = math.ceil(demand / BURN_PU)
        tal_need = BURN_FUEL*need_b + c7*C7_TALLOW_PER_ASM + CFG['tallowAllowancePerSec']
        if DRATE*(ta + len(new_ta)) < tal_need:
            free = [sid for sid in TALLOW_SPOTS if sid not in world.used_spots and sid not in new_ta]
            if free: new_ta.append(free[0]); continue
            need_b = max(burners, math.floor((DRATE*(ta+len(new_ta)) - c7*C7_TALLOW_PER_ASM - CFG['tallowAllowancePerSec']) / BURN_FUEL))
            g.capped = True
        break
    g.capped = getattr(g, 'capped', False)
    g.burners = max(0, need_b - burners)
    addc(g.cost, cost_of('tallow_burner', g.burners)); g.time += g.burners*B['tallow_burner']['buildSec']
    for sid in new_ta:
        sp = SPOTS[sid]; g.drills.append({'res': 'tallow', 'left': sp['perTile']*4, 'spot': sid})
        rt = Route(f"{g.name}.{sid}", sp['pos'], INLET, 'tallow', 'hab', g, coverage=world.P.get('lampCoverage', 1.0)); g.routes.append(rt)
        g.drills[-1]['route'] = rt
        belts = rt.len + CFG['beltsPerMachine']
        addc(g.cost, cost_of('drill')); addc(g.cost, cost_of('belt', belts)); addc(g.cost, cost_of('lamp', rt.lamps)); addc(g.cost, cost_of('power_mast', rt.masts))
        g.time += B['drill']['buildSec'] + belts*B['belt']['buildSec'] + (rt.lamps+rt.masts) + rt.len/CFG['walkTilesPerSec']
        g.n_lamps += rt.lamps
    if g.burners or new_ta: g.time += CFG['groupOverheadSec']
    return g

# ---------------- world ----------------
class World:
    def __init__(s, profile_name, seed=None, cycles=None, tapped=False, *, stock=None):
        s.pname = profile_name; s.P = SP['profiles'][profile_name]
        s.cycles = cycles or s.P.get('cycles', CFG['cycles'])
        s.rng = random.Random(CFG['seeds'][0] if seed is None else seed)
        s.groups = []; s.used_spots = set(); s.burners = 0
        s.stock = {'plate': 0, 'lime': 0, 'gear': 0, 'wire': 0, 'c7': 0, 'tallow': 0}
        s.A = 0.0; s.organs = 1 if tapped else 0; s.tapped = tapped
        s.queue = []; s.job = None; s.job_left = 0.0
        s.log = []; s.nights = []; s.quota_log = []; s.misses = 0; s.terminated = False; s.silent = False
        s.last_peak = None; s.visitor_seen = False; s.last_visitor_night = -9; s.sated_night = -9
        s.repair_q = []; s.repair_busy_until = 0; s.hatch = 'A'
        s.night = None; s.brown_s = {}; s.cycle_stats = {}
        # prebuilt
        pre = {'group': 'prebuilt', 'machines': [['drill', 1, None, ['ta_1']]], 'routes': [], 'cluster': None}
        g = Group(pre, 0); g.cost = {}
        g.routes = [Route('prebuilt.tallow', None, None, 'tallow', 'hab', g, length=PRE_TALLOW_LEN, needs_light=True, unlit=True),
                    Route('hab.perimeter', None, None, None, 'hab', g, length=14, needs_light=True)]
        g.drills[0]['route'] = g.routes[0]
        g.routes[1].lamps = 2; g.routes[0].lamps = 0
        s.finish(g); s.used_spots.add('ta_1'); s.burners = 2
        s.stock.update(starting_stock() if stock is None else stock)

    # aggregates
    def online_groups(s): return [g for g in s.groups if g.online]
    def all_routes(s): return [r for g in s.online_groups() for r in g.routes if r.active]
    def total_lamps(s): return sum(r.lamps for g in s.groups for r in g.routes if r.active) + sum(g.n_lamps for g in s.queue_groups())
    def queue_groups(s): return [j for j in s.queue] + ([s.job] if s.job else [])
    def total_machine_power(s): return sum(g.power() for g in s.groups) + sum(g.power() for g in s.queue_groups() if isinstance(g, Group))
    def count_role(s, role): return sum(g.asm.count(role) for g in s.groups)
    def tallow_drills(s): return sum(1 for g in s.groups for d in g.drills if d['res'] == 'tallow')

    def plan_cycle(s, c):
        cov = s.P.get('lampCoverage', 1.0)
        ref = MAP['referenceBuild']['cycles'].get(str(c), []) if s.P['buildRef'] else []
        ext = [x for x in s.P['extras'] if x['fromCycle'] == c]
        jobs = []
        for specs, tag in ((ref, ''), (ext, 'x')):
            if not specs: continue
            groups = [Group(sp, c, cov) for sp in specs]
            for g in groups:
                for d in g.drills: s.used_spots.add(d['spot'])
            pg = power_group(s, c, jobs + groups, tag)
            for d in pg.drills: s.used_spots.add(d['spot'])
            # power is planned against everything queued so far; its burners count once built
            pg.planned_burners = pg.burners
            jobs += [pg] + groups
            s._pending_burners = getattr(s, '_pending_burners', 0) + pg.burners
        s._pending_burners = 0
        return jobs

    def finish(s, g):
        g.online = True; s.groups.append(g)
        s.burners += getattr(g, 'burners', 0)
        for name in g.abandon:
            for gg in s.groups:
                if gg.name == name:
                    for r in gg.routes: r.active = False
        # Expansion groups can feed an existing return belt and assembler inlet.
        shared = next((old for old in s.groups if old.name == g.shared), None)
        g.connections = dict(shared.connections) if shared else {}
        g.connections.update({(rt.ends, rt.cargo): rt for rt in g.routes if rt.cargo})
        # Flex and co-located assemblers put their output on the group's return belt.
        returns = [rt for rt in g.routes if rt.ends == 'hab' and rt.cargo]
        if len(returns) == 1:
            for role in g.asm:
                for item in (('gear', 'wire') if role == 'flex' else (role,)):
                    g.connections.setdefault(('hab', item), returns[0])
        if getattr(g, 'lights', None) == 'prebuilt_tallow_belt':
            for gg in s.groups:
                for r in gg.routes:
                    if r.name == 'prebuilt.tallow': r.lamps = g.light_n; r.unlit = False

    # ---------------- main loop ----------------
    def run(s):
        s.queue = s.plan_cycle(1)
        # hatch A is prebuilt in the map; it only needs its Port route, which is part of cycle-1 reference build
        total = s.cycles*CYCLE
        for t in range(total):
            c = t//CYCLE + 1; tc = t % CYCLE; ph = phase_of(tc)
            if tc == 0 and c > 1:
                s.queue += s.plan_cycle(c) if c <= CFG['cycles'] else s.sandbox_jobs()
                s.cycle_stats[c] = {'plates': 0, 'out': 0, 'eff': 0.0, 'brown': 0, 'seeds_day': 0, 'seeds_night': 0, 'extracted': 0.0, 'repairs_day': 0}
                s.day_repairs(c)
            if tc == 0 and c == s.P.get('tapFromCycle', -1) and not s.tapped:
                s.tapped = True; s.organs = 1; s.A += ATT['instant']['glandTap']
            if tc == 0 and c == 1:
                s.cycle_stats[1] = {'plates': 0, 'out': 0, 'eff': 0.0, 'brown': 0, 'seeds_day': 0, 'seeds_night': 0, 'extracted': 0.0, 'repairs_day': 0}
            st = s.cycle_stats[c]
            if tc == T_DUSK: s.dusk(c)
            if tc == T_NIGHT: s.start_night(c)
            if tc == T_DAWN: s.dawn(c)
            s.construct(ph)
            if s.job is not None and ph == 'day': st['build'] = st.get('build', 0) + 1
            s.step(t, c, tc, ph, st)
        return s

    def sandbox_jobs(s):
        jobs = []
        for g in list(s.groups):
            for d in g.drills:
                if d['left'] <= 0 and d['res'] == 'ferrite_ore' and not d.get('replaced'):
                    free = [sid for sid, sp in SPOTS.items() if sp['resource'] == 'ferrite_ore' and sid not in s.used_spots]
                    if free:
                        d['replaced'] = True; s.used_spots.add(free[0])
                        jobs.append(Group({'group': f'reloc_{free[0]}', 'machines': [['drill', 1, None, [free[0]]]], 'routes': [{'from': SPOTS[free[0]]['pos'], 'to': g.cluster or HABC, 'cargo': 'ferrite_ore', 'ends': 'machine'}], 'cluster': g.cluster}, 0))
                        jobs[-1].smelters = 0; jobs[-1].target_group = g
        return jobs

    def day_repairs(s, c):
        n = sum(len(r.severed) for r in s.all_routes())
        for r in s.all_routes():
            for _ in list(r.severed):
                if s.stock['wire'] >= 1: s.stock['wire'] -= 1; r.severed.pop()
        s.cycle_stats[c]['repairs_day'] = n
        if n: s.queue.insert(0, _Delay(n * (B['lamp']['repair']['sec'] + CFG['defender']['repairTravelSec'])))

    def construct(s, ph):
        if ph != 'day': return
        if s.job is None and s.queue:
            # the player builds in queue order; a later group may jump ahead only if it uses none of what the head is short of
            head = s.queue[0]
            short = {k for k, v in head.cost.items() if s.stock[CK[k]] < v}
            for i, j in enumerate(s.queue):
                if getattr(j, 'shared', None) and not any(g.name == j.shared for g in s.groups): continue
                if i > 0 and any(j.cost.get(k, 0) > 0 for k in short): continue
                if all(s.stock[CK[k]] >= v for k, v in j.cost.items()):
                    for k, v in j.cost.items(): s.stock[CK[k]] -= v
                    s.job = s.queue.pop(i); s.job_left = s.job.time
                    break
        if s.job is not None:
            s.job_left -= 1
            if s.job_left <= 0:
                if isinstance(s.job, Group):
                    if getattr(s.job, 'target_group', None):
                        s.job.target_group.drills += s.job.drills; s.job.drills = []
                    s.finish(s.job)
                s.job = None

    # ---------------- per second ----------------
    def plan_work(s, groups, light, idle, tap, roles):
        """One second at full power, limited by inputs, deposits, Hold and receiver capacity."""
        stock = s.stock.copy()
        drills, assemblers = [], []
        work = Counter()
        tallow = []
        for g in groups:
            w = light[g]
            for resource, machine, recipe, count in (
                    ('ferrite_ore', 'smelter', 'ferrite_plate', g.smelters),
                    ('calcite', 'kiln', 'lime', g.kilns)):
                if not count or idle: continue
                rc = RC[recipe]
                sources = [(d, min(d['left'], DRATE*w*tap)) for d in g.drills if d['res'] == resource and d['left'] > 0]
                supply = sum(n for _, n in sources)
                qty = min(supply, count*w*tap*rc['in'][resource]/rc['sec'])
                if qty <= 0: continue
                for d, n in sources:
                    drills.append((d, g, recipe, n*qty/supply))
                # Wall-clock seconds, not tapped item-seconds: the tap speeds the drill and leaves its power draw alone.
                work[g, 'drill'] += qty/(DRATE*tap)
                work[g, machine] += qty/rc['in'][resource]*rc['sec']/tap
            for d in g.drills:
                if d['res'] == 'tallow' and d['left'] > 0:
                    tallow.append((d, min(d['left'], DRATE*w*tap)))
            local = {gg: Counter(gg.products) for gg in groups}
            for role in roles[g]:
                recipe = 'component7' if role == 'c7' else role
                rc = RC[recipe]
                inlet = 'mixed' if recipe == 'component7' else 'plate'
                src = stock if ('machine', inlet) in g.connections else local[g]
                n = min(w*tap/rc['sec'], *(src[i]/v for i, v in rc['in'].items()))
                if n <= 0: continue
                for i, v in rc['in'].items(): src[i] -= n*v
                assemblers.append((g, recipe, n))
                work[g, 'assembler'] += n*rc['sec']/tap
        return drills, assemblers, tallow, work

    def power_tick(s, c, st, lamps, work, tallow, recipe_fuel, tap):
        """Throttle to working demand, burn available fuel and bound inlet work by free space."""
        base = PW['hab'] + PW['lamp']*lamps + sum(PW[k]*v for (_, k), v in work.items())
        supply = BURN_PU*s.burners
        fuel = s.stock['tallow']
        cap = B['hab']['tallowCap']
        available = sum(q for _, q in tallow)
        # At the cap a burner creates inlet space. Solve q <= room + fuel used
        # (fuel used = fuel/PU * (base + drillPU * q/rate)), bounded by supply.
        fuel_per_pu = BURN_FUEL/BURN_PU
        room = cap - fuel
        planned = min(available, room + min(fuel, supply*fuel_per_pu))
        net_per_item = 1 - fuel_per_pu*PW['drill']/(DRATE*tap)
        if net_per_item > 0:
            planned = min(planned, (room + fuel_per_pu*base)/net_per_item)
        demand = base + PW['drill']*planned/(DRATE*tap)
        # Both the generators and the C7 inputs scale with the fraction of work
        # powered. Budget their common Stock together before either debits it.
        fuel_needed = demand*fuel_per_pu + recipe_fuel
        fuel_ratio = min(1.0, fuel/fuel_needed) if fuel_needed else 1.0
        output = min(supply, demand*fuel_ratio)
        burn = output*fuel_per_pu
        s.stock['tallow'] = max(0.0, fuel - burn)
        if output + 1e-9 < min(demand, supply): st['starve'] = st.get('starve', 0) + 1
        r = output/demand if demand else 1.0
        if r < 0.999: st['brown'] += 1; s.brown_s[c] = s.brown_s.get(c, 0) + 1
        # The 0.25 floor is only a blackout. Any power at all, even a deep brownout, scales every drill by r.
        scale = B['drill']['unpowered']['speedMult'] if r == 0 else r
        tal = min(cap - s.stock['tallow'], planned*scale)
        return r, tal, output, scale

    def step(s, t, c, tc, ph, st):
        if ph == 'night':
            for due, rt in list(s.night['pending_severs']):
                if t >= due:
                    s.night['pending_severs'].remove((due, rt))
                    if len(rt.severed) < rt.lamps:
                        rt.severed.append(t)
                        s.request_repair(rt, t)
                        s.night['event_seeds'] += GR['eventSeeds']['knocking']
        idle = (ph in s.P.get('idlePhases', ['dusk', 'night', 'dawn']) and c >= s.P['idleProductionAtNightFrom']
                and s.night is not None and TIERS.index(s.night['tier']) >= TIERS.index(s.P.get('idleFromTier', 'dormant')))
        groups = s.online_groups()
        routes = s.all_routes()
        for rt in routes: rt.clear()
        nh = EV['nightHold']
        hold = ph in nh['phases'] and s.night and TIERS.index(s.night['tier']) >= TIERS.index(nh['minTier'])
        dh = EV['dayHold']
        day_hold = ph == 'day' and TIERS.index(tier(s.A)) >= TIERS.index(dh['minTier'])
        day_zones = set(dh['zones'])
        def group_scale(g):
            scale = g.light_frac(t, getattr(s, 'last_r', 1.0)) if hold else 1.0
            if day_hold and g.cluster and zone_of(g.cluster) in day_zones:
                scale *= dh['rateMult']
            return scale
        light = {g: group_scale(g) for g in groups}
        tap = BR['glandTap']['productionSpeedMult'] if s.tapped else 1.0
        roles = {g: [role for a in g.asm if (role := s.pick_role(a, c, ph))] if not idle else [] for g in groups}
        drills, assemblers, tallow, work = s.plan_work(groups, light, idle, tap, roles)
        held = 0.0
        if any(w < 1 for w in light.values()):
            full = s.plan_work(groups, dict.fromkeys(groups, 1.0), idle, tap, roles)[3]
            held = sum(max(0.0, v - work[key]) for key, v in full.items())

        lamps = sum(rt.lamps_on(t) for rt in routes if ph != 'day' or rt.dark_zone)
        fuel_at_start = s.stock['tallow']
        recipe_fuel = sum(n*RC[recipe]['in'].get('tallow', 0) for _, recipe, n in assemblers)
        r, tal, output, drill_scale = s.power_tick(c, st, lamps, work, tallow, recipe_fuel, tap)
        withheld = held*r
        if hold: s.night['held_sec'] = s.night.get('held_sec', 0.0) + withheld
        elif day_hold: st['day_held'] = st.get('day_held', 0.0) + withheld

        # A co-located assembler has no machine inlet. It eats this group's plate output
        # before that output ships, and never pulls Hab stock off a belt that isn't there.
        made = []
        for g, recipe, planned_cycles in assemblers:
            rc = RC[recipe]
            inlet = 'mixed' if recipe == 'component7' else 'plate'
            rt = g.connections.get(('machine', inlet))
            n = planned_cycles*r
            if rt is None:
                for i, v in rc['in'].items():
                    n = min(n, g.products[i]/v)
                if n <= 0: continue
                for i, v in rc['in'].items(): g.products[i] -= n*v
            else:
                n = min(n, *(s.stock[i]/v for i, v in rc['in'].items()))
                if n <= 0: continue
                for i, v in rc['in'].items():
                    s.stock[i] -= n*v
                    rt.dispatch(i, n*v)
            made.append((rt, g, recipe, n))

        # Ship each batch on its own belt. Inputs survive this tick's trip before
        # becoming finished products on the return belt in the following tick.
        returns = []
        for g in groups:
            g.working = 0.0
            for item, n in list(g.products.items()):
                if n <= 1e-12:
                    del g.products[item]
                    continue
                rt = g.connections.get(('hab', item))
                # No return belt: the batch never reaches Stock. Crediting it here is the
                # same class of error as paying the quota for cargo the route cannot carry.
                if rt is None: continue
                rt.dispatch(item, n)
                returns.append((rt, item, n))
            g.products.clear()
        for rt, g, recipe, n in made:
            g.working += n*RC[recipe]['sec']/tap

        batches = []
        extracted = 0.0
        for d, g, recipe, planned_raw in drills:
            n = planned_raw*drill_scale
            d['left'] -= n
            rt = d['route']
            rt.dispatch(d['res'], n)
            cycles = n/RC[recipe]['in'][d['res']]
            g.working += n/(DRATE*tap) + cycles*RC[recipe]['sec']/tap
            batches.append((rt, g, recipe, cycles))
            extracted += n
        available = sum(q for _, q in tallow)
        inlet = []
        for d, qty in tallow:
            n = tal*(qty/available) if available else 0
            d['left'] -= n
            rt = d['route']
            rt.dispatch('tallow', n)
            inlet.append((rt, n))
            rt.group.working += n/(DRATE*tap)
        # The cap, not the brownout, is what cut the inlet: drills still had tallow and pulled less than their power scale allows.
        if available > 1e-9 and tal + 1e-6 < available*drill_scale:
            st['cap_bites'] = st.get('cap_bites', 0) + 1

        shipment = s.port_to_hatch(c, t)
        for rt in routes:
            if rt.ends == 'dead_end':
                n = min(B['hab']['portRate'], s.stock[rt.cargo], rt.len*B['belt']['itemsPerTile'] - rt.buffered)
                s.stock[rt.cargo] -= n
                rt.dispatch(rt.cargo, n)
        if ph == 'night': s.night_step(t, tc - T_NIGHT, c, r)
        for rt in routes:
            if rt.ends == 'dead_end': rt.buffered += rt.remaining
        if shipment:
            for item, n in shipment.manifest.items():
                s.delivered[item] = s.delivered.get(item, 0) + shipment.arrived(n)*s.hatch_mult(ph)
        for rt, item, n in returns: s.stock[item] += rt.arrived(n)
        # Sum the inlet shares once, bounded by the physical batch dispatched.
        s.stock['tallow'] += min(tal, math.fsum(rt.arrived(n) for rt, n in inlet))
        st['max_tallow'] = max(st.get('max_tallow', fuel_at_start), fuel_at_start, s.stock['tallow'])
        plates = 0.0
        out = tal
        for rt, g, recipe, n in batches:
            cycles = rt.arrived(n) if rt else 0
            for item, v in RC[recipe]['out'].items():
                qty = cycles*v
                g.products[item] += qty
                out += qty
                if item == 'plate': plates += qty
        for rt, g, recipe, n in made:
            # No inlet belt: the batch was fed on the spot, so nothing is left to arrive.
            cycles = n if rt is None else rt.arrived(n)
            for item, v in RC[recipe]['out'].items():
                qty = cycles*v
                g.products[item] += qty
                out += qty
                if item == 'plate': plates += qty
        extracted += tal
        st['plates'] += plates; st['out'] += out; st['extracted'] += extracted
        nameplate = min(sum(d['res'] == 'ferrite_ore' and d['left'] > 0 for g in groups for d in g.drills)*DRATE,
                        sum(g.smelters for g in groups)*SM_IN)
        st['eff'] += plates/nameplate if nameplate else 0
        fab = B['hab']['fabricator']
        for it, fl in fab['floors'].items():
            if s.stock[it] < fl: s.stock[it] += fab['perSec']; st['fab'] = st.get('fab', 0) + fab['perSec']
        noise = 0.0
        for (_, k), v in work.items():
            # Unpowered drills still make noise in proportion to the floor. Other machines are silent without power.
            factor = drill_scale if k == 'drill' else r
            noise += NZ[k]*v*factor
        noise += NZ['drill']*(tal/(DRATE*tap)) + NZ['tallow_burner']*output/BURN_PU
        gain = (ATT['kExtraction']*extracted + ATT['kNoise']*noise)/60
        if ph in ATT['nightGainPhases']: gain *= ATT['nightGainMult']
        dec = 0
        if ph in ATT['decay']['phases']:
            dec = max(ATT['decay']['min'], ATT['decay']['base'] - noise/ATT['decay']['noiseDivisor'])/60
        s.A += gain - dec
        # Dawn is part of the dark interval (growth.nightPhases), so its extraction ages with the night seeds.
        if ph in GR['nightPhases']: st['seeds_night'] += extracted/GR['woundSeedEveryItems']
        else: st['seeds_day'] += extracted/GR['woundSeedEveryItems']
        s.A = max(ATT['baselinePerOrgan']*s.organs, min(100.0, s.A))
        s.last_r = r

    def pick_role(s, role, c, ph='day'):
        if role != 'flex': return role
        # a Day-only deliverer spends the night stocking tomorrow's quota; everyone else works toward the quota posted today
        q = s.quota_for(c + 1 if (ph != 'day' and s.P.get('hatch', 'night') == 'day') else c) or {}
        nxt = s.next_cost_estimate(c)
        dg = nxt.get('G', 0) + q.get('gear', 0) - s.stock['gear']
        dw = nxt.get('W', 0) + q.get('wire', 0) - s.stock['wire']
        if dg <= 0 and dw <= 0: return None
        return 'gear' if dg >= dw else 'wire'

    def next_cost_estimate(s, c):
        if not hasattr(s, '_nce'): s._nce = {}
        if c not in s._nce:
            tot = {}
            for j in s.queue_groups(): addc(tot, j.cost)
            ref = REF_COSTS.get(c+1, {})
            s._nce[c] = addc(dict(ref), tot)
        return s._nce[c]

    def quota_for(s, c):
        if s.silent: return None
        if c <= CFG['cycles']:
            for q in QU['quotas']:
                if q['cycle'] == c: return q['items']
        sb = QU['sandbox']; base = [q for q in QU['quotas'] if q['cycle'] == sb['basedOn']][0]['items']
        mult = min(sb['capMult'], 1 + sb['growthPerCycle']*(c - sb['basedOn']))
        return {k: int(round(v*mult/10.0))*10 for k, v in base.items()}

    def hatch_mult(s, ph):
        """Credit one delivered item earns toward the quota in this phase (v5: Dusk and Night pay more)."""
        H = QU['hatch']
        return H['nightPayMult'] if ph in H['nightPayPhases'] else 1.0

    def delivery_window(s):
        """Phases in which this profile sends items to the Hatch. 'night' = waits for the premium (Dusk, Night); 'day' = delivers in Day only."""
        H = QU['hatch']; pol = s.P.get('hatch', 'night')
        return H['nightPayPhases'] if pol == 'night' else ['day']

    def port_to_hatch(s, c, t):
        ph = phase_of(t % CYCLE)
        q = s.quota_for(c)
        if not q or ph not in QU['hatch']['openPhases'] or ph not in s.delivery_window(): return None
        line = next((rt for rt in s.all_routes() if rt.cargo == 'quota' and rt.group.name == 'hatch_' + s.hatch.lower()), None)
        if line is None: return None
        if not hasattr(s, 'delivered') or s.delivered.get('_c') != c: s.delivered = {'_c': c}
        m = s.hatch_mult(ph)
        budget = min(QU['hatch']['itemsPerSec'], B['hab']['portRate'], B['belt']['speedTilesPerSec']*B['belt']['itemsPerTile'])
        reserve = {}
        if s.job is None and s.queue:
            # a night deliverer has finished building by Dusk and only protects the next job; a day deliverer builds first
            for j in (s.queue if s.P.get('hatch', 'night') == 'day' else s.queue[:1]):
                for k, v in j.cost.items(): reserve[CK[k]] = reserve.get(CK[k], 0) + v
        for item, need in q.items():
            left = need - s.delivered.get(item, 0)
            if left <= 1e-9 or budget <= 0: continue
            n = min(left/m, budget, max(0, s.stock[item] - reserve.get(item, 0)))
            line.dispatch(item, n)
            s.stock[item] -= n
            budget -= n
        return line

    # ---------------- dusk / night / dawn ----------------
    def dusk(s, c):
        fl = ATT['floorAtDusk'].get(str(c))
        if fl is None: fl = min(ATT['sandboxFloor']['cap'], ATT['floorAtDusk']['5'] + ATT['sandboxFloor']['perNight']*(c-5))
        s.A = max(s.A, fl)
        s.A_dusk = s.A
        s.day_close = s.margin_parts(c) if s.P.get('hatch', 'night') == 'day' else None   # a day deliverer's slack is what the Hatch window closed with

    def start_night(s, c):
        A = s.A_dusk; T = tier(A)
        tp = DIR['tpBase'] + math.floor(A/10)*DIR['tpPerTenAttention'] + c*DIR['tpPerNight']
        if c == 1: peak = DIR['night1']['peak']
        else:
            w = dict(DIR['peakWeightsByTier'][T])
            if s.tapped and TIERS.index(T) >= TIERS.index(DIR['visitorPeakIfGlandTapped']) and T != 'roused':
                w = {'visitor': 0.7, **{k: v*0.3/sum(w.values()) for k, v in w.items()}}
            if DIR['noRepeatPeak'] and s.last_peak in w and len(w) > 1: w.pop(s.last_peak)
            if 'visitor' in w and (s.last_visitor_night == c-1): w.pop('visitor')
            peak = weighted(s.rng, w)
        pc = EVD[peak]['cost']
        mult = DIR['budgetMult']['standard'] * (DIR['satedMinorMult'] if s.sated_night == c-1 else 1)
        budget = math.floor((tp - pc)*mult)
        sp = DIR['minorSpacingByTier'][T]
        slots = list(range(DIR['quietUntilSec'], DIR['peakAtSec'], sp))
        aft = list(range(DIR['peakAtSec'] + DIR['aftermath']['startAfterPeakSec'], DIR['aftermath']['endSec'], sp))
        s.night = {'c': c, 'tier': T, 'A': A, 'tp': tp, 'peak': peak, 'budget': budget, 'slots': slots, 'aft': aft, 'spent': pc,
                   'bu_cap': math.ceil(budget*DIR['buildUpShare']), 'bu_spent': 0,
                   'events': [], 'log': [], 'uses': {}, 'feeders': [], 'visitor': None, 'lost': 0.0, 'lost_consumer': 0.0,
                   'out_at_start': s.cycle_stats[c]['out'], 'inside': s.P['night'] == 'hide', 'quota_hits': 0, 'glimpse': False, 'setpiece': None, 'pending_severs': [], 'event_seeds': 0, 't0': c*CYCLE - CYCLE + T_NIGHT}
        s.last_peak = peak
        if peak == 'visitor': s.visitor_seen = True; s.last_visitor_night = c
        if not s.visitor_seen and c == DIR['glimpseIfNoVisitorByNight']: s.night['glimpse'] = True; s.visitor_seen = True

    def night_step(s, t, nt, c, r):
        N = s.night
        piece = DIR['night1']['setPiece']
        if c == 1 and nt == piece['atSec'] and (N['inside'] or s.P.get('night1InHabLight', False)):
            s.fire(piece['event'], t, c, r)
        in_bu = nt in N['slots'] and N['bu_spent'] < N['bu_cap']
        if (in_bu or nt in N['aft']) and N['budget'] > 0:
            allowance = min(N['budget'], N['bu_cap'] - N['bu_spent']) if in_bu else N['budget']
            elig = {}
            allowed = DIR['night1']['minors'] if c == 1 else [e['id'] for e in EV['events'] if e['class'] == 'minor']
            for eid in allowed:
                e = EVD[eid]
                if e['cost'] > allowance or TIERS.index(e['minTier']) > TIERS.index(N['tier']): continue
                if eid == 'teletype' and N['uses'].get(eid, 0) >= DIR['teletypeMaxPerNight']: continue
                elig[eid] = e['weight'] * (0.5 ** N['uses'].get(eid, 0))
            if elig:
                eid = weighted(s.rng, elig)
                if s.fire(eid, t, c, r):
                    N['budget'] -= EVD[eid]['cost']; N['spent'] += EVD[eid]['cost']; N['uses'][eid] = N['uses'].get(eid, 0) + 1
                    if in_bu: N['bu_spent'] += EVD[eid]['cost']
        if nt == DIR['peakAtSec']: s.fire(N['peak'], t, c, r, peak=True)
        # ongoing feeders
        tier_i = TIERS.index(N['tier'])
        for f in N['feeders']:
            if f['until'] > t:
                rt = f['route']
                if rt.dark_tiles(t, r) < EVD['feeders']['target']['minDarkTiles']: f['until'] = t; continue
                f['eaten'] += s.lose(rt, EVD['feeders']['act']['itemsPerSecByTier'][tier_i])
        # graze: the dark eats from unlit moving cargo belts
        gz = EV['graze']['perDarkTilePerSecByTier'][tier_i]
        if gz > 0:
            for rt in s.all_routes():
                if rt.cargo and rt.flow > 0:
                    d = rt.dark_tiles(t, r)
                    if d > 0: N['grazed'] = N.get('grazed', 0) + s.lose(rt, d*gz)
        # visitor
        v = N['visitor']
        if v and t < v['until']:
            if (t - v['start']) % v['snuff_every'] == 0 and t > v['start']:
                rt = s.visitor_target_route(t)
                if rt: rt.severed.append(t); s.request_repair(rt, t); s.L(t, f"visitor snuffs a lamp on {rt.name}")
        # lamp cascade
        for rt in s.all_routes():
            if rt.severed and len(rt.severed) < rt.lamps:
                last = max(rt.severed)
                if t - last >= EV['lampCascade']['everySec']: rt.severed.append(t); s.request_repair(rt, t); s.L(t, f"cascade: next lamp on {rt.name} dies")
        # defender repairs
        if s.P['night'] == 'defend': s.do_repairs(t)
        # hiding
        if N['inside'] and nt >= ATT['perSec']['insideAtNightAfterSec']: s.A += ATT['perSec']['insideAtNight']

    def L(s, t, msg):
        if s.night is not None: s.night['log'].append((t - s.night['t0'], msg))

    def fire(s, eid, t, c, r, peak=False):
        N = s.night; routes = s.all_routes(); D = s.P['CFGD'] if 'CFGD' in s.P else CFG['defender']
        N['events'].append(eid)
        ok = s._fire(eid, t, c, r, routes, D, N)
        if not ok: s.L(t, f"{eid}: no target (refunded)")
        return ok

    def _fire(s, eid, t, c, r, routes, D, N):
        if eid == DIR['night1']['setPiece']['event']:
            N['setpiece'] = t - N['t0']
            s.L(t, 'three knocks at the Hab')
            return True
        if eid in ('teletype',): s.L(t, 'teletype intrusion'); return True
        if eid == 'flicker':
            cands = {rt: (2 if rt.dark_zone else 1)*rt.lamps_on(t) for rt in routes if rt.lamps_on(t) > 0}
            if not cands: return False
            rt = weighted(s.rng, cands)
            s.L(t, f"flicker on {rt.name}")
            U = DIR['unattended']
            if N['inside'] and c >= U['fromNight'] and t - N['t0'] >= U['insideAfterSec'] and U['flickerBecomesSever']:
                rt.severed.append(t); N['unattended'] = N.get('unattended', 0) + 1
            elif r < 1 or TIERS.index(N['tier']) >= 2: rt.off_until.append(t + EVD['flicker']['act']['offSec'])
            return True
        if eid == 'feeders':
            FT = EVD['feeders']['target']
            cands = [(rt.dark_tiles(t, r)*rt.flow, rt) for rt in routes if rt.cargo and rt.flow > 0 and rt.ends not in FT['ignoreEnds'] and rt.dark_tiles(t, r) >= FT['minDarkTiles']]
            if not cands: return False
            rt = max(cands, key=lambda x: x[0])[1]
            dur = EVD['feeders']['act']['durationSec']
            if s.P['night'] == 'defend': dur = min(dur, D['feedersReactionSec'])
            N['event_seeds'] += GR['eventSeeds'][eid]
            N['feeders'].append({'route': rt, 'until': t + dur, 'eaten': 0.0})
            s.L(t, f"feeders on {rt.name} ({rt.cargo}, {rt.dark_tiles(t, r):.0f} dark tiles, {rt.flow:.1f} items/s)")
            if rt.cargo == 'quota': N['quota_hits'] += 1
            return True
        if eid == 'knocking':
            KT = EVD['knocking']['target']
            cands = [((KT['quotaWeight'] if rt.cargo == 'quota' else 1)*(KT['darkZoneWeight'] if rt.dark_zone else 1)*s.work(rt), rt)
                     for rt in routes if rt.lamps_on(t) > 0 and rt.ends not in KT['ignoreEnds'] and s.work(rt) > 0]
            if not cands: N['events'].append('knock_hab'); return True
            rt = max(cands, key=lambda x: x[0])[1]
            N['pending_severs'].append((t + EVD['knocking']['telegraph']['sec'], rt))
            s.L(t, f"knocking telegraphed; severs outermost lamp on {rt.name} at +{EVD['knocking']['telegraph']['sec']}s")
            if rt.cargo == 'quota': N['quota_hits'] += 1
            return True
        if eid == 'visitor':
            a = EVD['visitor']['act']
            if s.P['night'] == 'defend':
                dur = D['visitorBanishSec']; every = int(a['snuffEverySecUnwatched']/(1 - D['visitorWatchedFraction']))
                s.A += min(ATT['perSec']['visitorGazeCapPerEncounter'], dur*D['visitorWatchedFraction']*ATT['perSec']['visitorGaze'])
            else:
                dur = a['timeoutSec']; every = a['snuffEverySecUnwatched']
            N['visitor'] = {'start': t, 'until': t + dur, 'snuff_every': every}
            s.L(t, f"visitor arrives (stays {dur}s, snuffs a lamp every {every}s while unwatched)")
            return True
        return True

    def visitor_target_route(s, t):
        routes = [rt for rt in s.all_routes() if rt.lamps_on(t) > 0]
        hab = [rt for rt in routes if rt.name == 'hab.perimeter']
        if s.P['night'] == 'hide':
            worky = [rt for rt in routes if s.work(rt) > 0]
            if worky: return max(worky, key=s.work)
            return hab[0] if hab else None
        busy = [rt for rt in routes if rt.severed]
        if busy: return busy[0]
        return max(routes, key=s.work) if routes else None

    def work(s, rt):
        if rt.cargo: return rt.flow
        if getattr(rt.group, 'cluster_route', None) is rt: return rt.group.working*EVD['knocking']['target']['clusterItemsPerSecPerMachine']
        return 0.0

    def request_repair(s, rt, t):
        if s.P['night'] == 'defend': s.repair_q.append((rt, t))

    def do_repairs(s, t):
        D = CFG['defender']
        if t < s.repair_busy_until or not s.repair_q: return
        rt, ts = s.repair_q[0]
        if t < ts + D['repairReactionSec']: return
        s.repair_q.pop(0)
        if rt.severed and s.stock['wire'] >= B['lamp']['repair']['W']:
            s.stock['wire'] -= B['lamp']['repair']['W']; rt.severed.remove(min(rt.severed)); s.L(t, f"player repairs a lamp on {rt.name}")
            s.repair_busy_until = t + D['repairTravelSec'] + B['lamp']['repair']['sec']

    def lose(s, rt, n):
        N = s.night
        n = min(n, rt.remaining)
        rt.remaining -= n
        N['lost'] += n
        if rt.ends in EV['sated']['countsRoutesEnding']: N['lost_consumer'] += n
        return n

    def margin_parts(s, c):
        """Quota slack per item: (credit delivered + free Stock at the profile's own pay rate) / quota - 1. Free = Stock minus the next cycle's reference build."""
        q = s.quota_for(c)
        if not q: return {}
        dl = getattr(s, 'delivered', {}) if getattr(s, 'delivered', {}).get('_c') == c else {}
        nxt = REF_COSTS.get(c+1, {}); mult = 1.0 if s.P.get('hatch', 'night') == 'day' else QU['hatch']['nightPayMult']
        return {i: (dl.get(i, 0) + max(0, s.stock[i] - nxt.get({'plate': 'P', 'gear': 'G', 'lime': 'L', 'wire': 'W'}.get(i, '-'), 0))*mult)/v - 1 for i, v in q.items()}

    def retire_hatch_a(s):
        """Hatch A sinks at Dawn 2. Its route stops carrying power and cargo at the same moment the letter flips."""
        s.hatch = 'B'
        for g in s.groups:
            if g.name == 'hatch_a':
                for rt in g.routes: rt.active = False

    def dawn(s, c):
        N = s.night
        out_night = s.cycle_stats[c]['out'] - N['out_at_start']
        sated = False
        if out_night > 0 and N['lost_consumer'] >= EV['sated']['lossFractionOfNightOutput']*out_night and c - s.sated_night >= EV['sated']['cooldownNights']:
            sated = True; s.sated_night = c; s.A = max(ATT['baselinePerOrgan']*s.organs, s.A + EV['sated']['attention'])
        for rt in s.all_routes(): rt.off_until = []
        s.repair_q = []
        # quota
        q = s.quota_for(c); res = None
        if q:
            dl = getattr(s, 'delivered', {}) if getattr(s, 'delivered', {}).get('_c') == c else {}
            met = all(dl.get(i, 0) >= v - 1e-6 for i, v in q.items())
            m = s.day_close if s.P.get('hatch', 'night') == 'day' and s.day_close is not None else s.margin_parts(c)
            margin = min(m.values()); item_m = m
            if met: s.misses = 0
            else:
                s.misses += 1; s.A += ATT['instant']['missedQuota']
                # Dawn 5 is the last MVP cycle: a missed Quota 5 is the Terminated ending, not a restore.
                last = QU['termination']['appliesCycles'][1]
                if c < last and c < CFG['cycles'] and s.misses >= QU['termination']['consecutiveMisses']: s.terminated = True
                if c > CFG['cycles'] and QU['sandbox']['onMiss'] == 'concern_silent': s.silent = True
            res = {'met': met, 'margin': margin, 'items': item_m}
        if c == 2: s.retire_hatch_a()
        # growth workload for this cycle
        st = s.cycle_stats[c]
        dawn_seeds = math.floor(s.A/GR['dawnSeedsPerAttention'])
        work = st['seeds_day']*growth_cost('day', s.A) + (st['seeds_night'] + dawn_seeds + N['event_seeds'])*growth_cost('night', s.A)
        s.nights.append({'c': c, 'A': N['A'], 'tier': N['tier'], 'tp': N['tp'], 'peak': N['peak'], 'spent': N['spent'], 'events': N['events'],
                         'lost': N['lost'], 'lost_consumer': N['lost_consumer'], 'out_cycle': st['out'], 'out_night': out_night, 'sated': sated,
                         'quota': res, 'work': work/DAY, 'eff': st['eff'], 'brown': st['brown'], 'quota_hits': N['quota_hits'],
                         'glimpse': N['glimpse'], 'setpiece': N['setpiece'], 'tallow_drills': s.tallow_drills(), 'burners': s.burners,
                         'stock_tallow': s.stock['tallow'], 'severed_end': sum(len(r.severed) for r in s.all_routes()),
                         'log': N['log'], 'build': st.get('build', 0)/DAY, 'plates': st['plates'], 'grazed': N.get('grazed', 0),
                         'held_sec': N.get('held_sec', 0) + st.get('day_held', 0), 'starve': st.get('starve', 0), 'cap_bites': st.get('cap_bites', 0),
                         'fab': st.get('fab', 0), 'unattended': N.get('unattended', 0), 'delivered': {k: v for k, v in getattr(s, 'delivered', {}).items() if k != '_c'},
                         'stock': {k: round(v) for k, v in s.stock.items()}, 'quota_items': q, 'A_end': s.A, 'feeders_eaten': sum(f['eaten'] for f in N['feeders'])})
        s.night = None

class _Delay:
    def __init__(s, sec): s.cost = {}; s.time = sec; s.n_lamps = 0

def weighted(rng, w):
    items = list(w.items()); tot = sum(v for _, v in items)
    x = rng.random()*tot
    for k, v in items:
        x -= v
        if x <= 0: return k
    return items[-1][0]

def inlet_cargo(recipe):
    return 'mixed' if recipe == 'component7' else 'plate'

def route_problems(groups):
    """Output that would reach Stock without a belt. Drills need their own route; every finished good needs a return connection (a co-located assembler's output may share the group's single return). An assembler needs a machine inlet, or it must sit on the group that produces that input."""
    problems = []
    for g in groups:
        for d in g.drills:
            if 'route' not in d: problems.append(f"{g.name}: drill {d.get('spot')} has no belt")
        needed = []
        if g.smelters: needed.append('plate')
        if g.kilns: needed.append('lime')
        for role in dict.fromkeys(g.asm):
            needed += ['gear', 'wire'] if role == 'flex' else [role]
            recipe = 'component7' if role == 'c7' else role
            cargo = inlet_cargo(recipe)
            local = (cargo == 'plate' and g.smelters) or (cargo == 'lime' and g.kilns)
            if not local and ('machine', cargo) not in getattr(g, 'connections', {}):
                problems.append(f"{g.name}: assembler has no {cargo} inlet")
        for cargo in needed:
            if ('hab', cargo) not in getattr(g, 'connections', {}):
                problems.append(f"{g.name}: no {cargo} route ending at hab")
    return problems

def cap_limited(stats):
    """The Hab tallow cap held inlet back while drills still had tallow in the ground."""
    return stats.get('cap_bites', 0) > 0

def profile_route_problems():
    """Every shipped profile, with its power groups and extras finished the same way a run finishes them."""
    problems = []
    for name in SP['profiles']:
        w = World(name, stock={})
        for c in range(1, CFG['cycles']+1):
            for j in World.plan_cycle(w, c):
                if isinstance(j, Group): w.finish(j)
        problems += [f"{name}: {p}" for p in route_problems(w.groups)]
    return problems

def _ref_costs():
    """Construction cost of each cycle's reference plan (used for reserves and starting Stock)."""
    w = World('reference', stock={})
    out = {}
    for c in range(1, CFG['cycles']+1):
        # Dawn 2 retires Hatch A before cycle 3 is planned, so its lamps leave the power budget.
        if c >= 3: w.retire_hatch_a()
        jobs = World.plan_cycle(w, c); tot = {}
        for j in jobs:
            addc(tot, j.cost); w.finish(j)
        out[c] = tot
    return out
REF_COSTS = _ref_costs()
def starting_stock():
    k = CFG['startingStockSlack']; st = {}
    for x, ncyc in CFG['startingStockCycles'].items():
        v = sum(REF_COSTS[c].get(x, 0) for c in range(1, ncyc+1))
        st[CK[x]] = 2*math.ceil(v*k/2)
    st['tallow'] = CFG['startingTallow']
    return st

def run_profile(name, **kw): return World(name, **kw).run()
