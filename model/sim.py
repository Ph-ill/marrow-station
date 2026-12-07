"""Marrow Station MVP simulation harness (v5).
1-second steps, rate-based belts. Reads only gdd/data/*.json. Models construction (sequential queue, Stock-gated),
power + burners fed from Hab Stock tallow, tallow drills into Stock (blocked at the Hab tallow cap), production,
assembler roles, Port -> Hatch delivery (open all day, Dusk and Night pay nightPayMult; profiles pick a delivery window), Attention, the Night Director and the 5 MVP events, lamp severing and
cascades, player night behaviour (defend / hide), Sated, growth/pruning workload and quotas.
Every number used comes from the data files or data/sim_profiles.json (behaviour assumptions)."""
import json, math, os, random, statistics

DATA = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'data')
def load(n): return json.load(open(os.path.join(DATA, n)))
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
KL_IN = RC['lime']['in']['calcite']/RC['lime']['sec']                                 # calcite/s per kiln
KL_OUT = RC['lime']['out']['lime']/RC['lime']['in']['calcite']                        # lime per calcite
GEAR_S, GEAR_IN = RC['gear']['sec'], RC['gear']['in']['plate']
WIRE_S, WIRE_OUT = RC['wire']['sec'], RC['wire']['out']['wire']
C7 = RC['component7']; C7_S = C7['sec']
PW = {k: B[k]['power'] for k in ('drill', 'smelter', 'kiln', 'assembler', 'lamp', 'hab')}
NZ = {k: B[k]['noise'] for k in ('drill', 'smelter', 'kiln', 'assembler', 'tallow_burner')}
BURN_PU = -B['tallow_burner']['power']; BURN_FUEL = B['tallow_burner']['fuelPerSecAtFullLoad']
C7_TALLOW_PER_ASM = C7['in']['tallow']/C7_S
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
def growth_cost(kind, A):
    """Expected prune-seconds for one seed. kind 'day': found by a patrol every N s in Dim; 'night': found at the next Day start, aged in Dark x night factor."""
    key = (kind, int(round(A/25))*25)
    if key not in _GT:
        rnd = random.Random(11); vals = []
        for i in range(150):
            if kind == 'day': vals.append(_seed_cost(GR['p0'], key[1], GR['lightMult']['dim'], 1.0, rnd.randint(0, CFG['patrol']['dayPatrolEverySec']), rnd))
            else: vals.append(_seed_cost(GR['p0'], key[1], GR['lightMult']['dark'], GR['nightMult'], rnd.randint(CYCLE - T_DAWN, CYCLE - T_DUSK), rnd))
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
        s.flow = 0.0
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
        belts += CFG['beltsPerMachine'] * n_mach
        lamps = sum(r.lamps for r in s.routes); masts = sum(r.masts for r in s.routes)
        s.cluster_route = None; s.ideal_cluster_lamps = 0; s.n_mach = n_mach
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
        belts = rt.len + CFG['beltsPerMachine']
        addc(g.cost, cost_of('drill')); addc(g.cost, cost_of('belt', belts)); addc(g.cost, cost_of('lamp', rt.lamps)); addc(g.cost, cost_of('power_mast', rt.masts))
        g.time += B['drill']['buildSec'] + belts*B['belt']['buildSec'] + (rt.lamps+rt.masts) + rt.len/CFG['walkTilesPerSec']
        g.n_lamps += rt.lamps
    if g.burners or new_ta: g.time += CFG['groupOverheadSec']
    return g

# ---------------- world ----------------
class World:
    def __init__(s, profile_name, seed=None, cycles=None, tapped=False):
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
        g.routes[1].lamps = 2; g.routes[0].lamps = 0
        g.online = True; s.groups.append(g); s.used_spots.add('ta_1'); s.burners = 2
        hatch = Group({'group': 'hatch_a', 'machines': [], 'routes': [{'from': [48, 53], 'to': [54, 52], 'cargo': 'quota', 'ends': 'hatch'}], 'cluster': None}, 0)
        s.hatch_a_template = hatch
        start = starting_stock()
        s.stock.update(start)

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
        if g.name == 'hatch_b': s.hatch_b_online = True
        if getattr(g, 'lights', None) == 'prebuilt_tallow_belt':
            for gg in s.groups:
                for r in gg.routes:
                    if r.name == 'prebuilt.tallow': r.lamps = g.light_n; r.unlit = False

    # ---------------- main loop ----------------
    def run(s):
        s.hatch_b_online = False
        s.queue = s.plan_cycle(1)
        # hatch A is prebuilt in the map; it only needs its Port route, which is part of cycle-1 reference build
        total = s.cycles*CYCLE
        cyc = {}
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
    def step(s, t, c, tc, ph, st):
        idle = (ph in s.P.get('idlePhases', ['dusk', 'night', 'dawn']) and c >= s.P['idleProductionAtNightFrom']
                and s.night is not None and TIERS.index(s.night['tier']) >= TIERS.index(s.P.get('idleFromTier', 'dormant')))
        G = s.online_groups()
        # night hold: machines produce only in proportion to their working cluster light (previous second's power ratio)
        NH = EV['nightHold']
        hold = ph in NH['phases'] and s.night is not None and TIERS.index(s.night['tier']) >= TIERS.index(NH['minTier'])
        W = {g: (g.light_frac(t, getattr(s, 'last_r', 1.0)) if hold else 1.0) for g in G}
        fe = [d for g in G for d in g.drills if d['res'] == 'ferrite_ore' and d['left'] > 0]
        ca = [d for g in G for d in g.drills if d['res'] == 'calcite' and d['left'] > 0]
        ta = [d for g in G for d in g.drills if d['res'] == 'tallow' and d['left'] > 0]
        fe_w = sum(W[g] for g in G for d in g.drills if d['res'] == 'ferrite_ore' and d['left'] > 0)
        ca_w = sum(W[g] for g in G for d in g.drills if d['res'] == 'calcite' and d['left'] > 0)
        sm = sum(g.smelters for g in G); kl = sum(g.kilns for g in G)
        sm_w = sum(g.smelters*W[g] for g in G); kl_w = sum(g.kilns*W[g] for g in G)
        roles = [x for g in G for x in g.asm]
        role_w = [W[g] for g in G for x in g.asm]
        held = hold and any(W[g] < 0.999 for g in G)
        if held and s.night: s.night['held_sec'] = s.night.get('held_sec', 0) + 1
        night_lamps = ph != 'day'
        lamps_on = sum(r.lamps_on(t) for r in s.all_routes() if night_lamps or r.dark_zone)
        prod_mult = 0 if idle else 1
        tap = BR['glandTap']['productionSpeedMult'] if s.tapped else 1.0
        # assembler roles this second
        act = [(s.pick_role(x, c, ph), w) for x, w in zip(roles, role_w)] if not idle else []
        act = [(x, w) for x, w in act if x and w > 0]
        act_roles = [x for x, _ in act]
        demand = PW['hab'] + PW['lamp']*lamps_on + prod_mult*(PW['drill']*(len(fe) + len(ca)) + PW['smelter']*sm + PW['kiln']*kl) + PW['assembler']*len(act_roles) + PW['drill']*len(ta)
        supply = BURN_PU*s.burners
        load = min(1.0, demand/supply) if supply else 0
        burn = BURN_FUEL*s.burners*load
        if s.stock['tallow'] >= burn: fuel_ok = 1.0
        else: fuel_ok = s.stock['tallow']/burn if burn else 0
        s.stock['tallow'] -= burn*fuel_ok
        if fuel_ok < 0.999: st['starve'] = st.get('starve', 0) + 1
        r = min(1.0, supply*fuel_ok/demand) if demand else 1.0
        if r < 0.999: st['brown'] += 1; s.brown_s[c] = s.brown_s.get(c, 0) + 1
        sp_d = max(B['drill']['unpowered']['speedMult'], r)
        # production
        ore = prod_mult*fe_w*DRATE*sp_d
        plates = min(ore, sm_w*SM_IN*r*tap*prod_mult)
        calc = prod_mult*ca_w*DRATE*sp_d
        lime = min(calc, kl_w*KL_IN*r*tap*prod_mult)*KL_OUT
        tal_rate = len(ta)*DRATE*sp_d
        cap = B['hab']['tallowCap']
        tal = tal_rate if s.stock['tallow'] < cap else min(tal_rate, burn)
        self_deplete(fe, plates); self_deplete(ca, 2*lime); self_deplete(ta, tal)
        s.stock['plate'] += plates; s.stock['lime'] += lime; s.stock['tallow'] += tal
        out = plates + lime + tal
        for role, w in act:
            k = r*tap*w
            if role == 'gear':
                n = min(k/GEAR_S, s.stock['plate']/GEAR_IN); s.stock['plate'] -= GEAR_IN*n; s.stock['gear'] += n; out += n
            elif role == 'wire':
                n = min(k/WIRE_S, s.stock['plate']); s.stock['plate'] -= n; s.stock['wire'] += WIRE_OUT*n; out += WIRE_OUT*n
            elif role == 'c7':
                n = min(k/C7_S, s.stock['gear']/C7['in']['gear'], s.stock['lime']/C7['in']['lime'], s.stock['tallow']/C7['in']['tallow'])
                s.stock['gear'] -= C7['in']['gear']*n; s.stock['lime'] -= C7['in']['lime']*n; s.stock['tallow'] -= C7['in']['tallow']*n; s.stock['c7'] += n; out += n
        extracted = plates + 2*lime + tal
        st['plates'] += plates; st['out'] += out; st['extracted'] += extracted
        nameplate = min(len(fe)*DRATE, sm*SM_IN)
        st['eff'] += plates/nameplate if nameplate else 0
        FAB = B['hab']['fabricator']
        for it, fl in FAB['floors'].items():
            if s.stock[it] < fl: s.stock[it] += FAB['perSec']; st['fab'] = st.get('fab', 0) + FAB['perSec']
        # flows for targeting
        moved = s.port_to_hatch(c, t)
        s.set_flows(G, ore, plates, calc, lime, tal, moved, act_roles)
        # noise / attention
        noise = (prod_mult*(NZ['drill']*(fe_w + ca_w)*sp_d + NZ['smelter']*sm_w*(1 if plates > 0 else 0) + NZ['kiln']*kl_w*(1 if lime > 0 else 0))
                 + NZ['assembler']*len(act_roles) + NZ['drill']*len(ta)*(tal/tal_rate if tal_rate else 0) + NZ['tallow_burner']*s.burners*load)
        gain = (ATT['kExtraction']*extracted + ATT['kNoise']*noise)/60
        if ph in ATT['nightGainPhases']: gain *= ATT['nightGainMult']
        dec = 0
        if ph in ATT['decay']['phases']:
            dec = max(ATT['decay']['min'], ATT['decay']['base'] - noise/ATT['decay']['noiseDivisor'])/60
        s.A += gain - dec
        if ph == 'day': st['seeds_day'] += extracted/GR['woundSeedEveryItems']
        else: st['seeds_night'] += extracted/GR['woundSeedEveryItems']
        # night
        if ph == 'night': s.night_step(t, tc - T_NIGHT, c, r)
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
        q = s.quota_for(c)
        if not q: return 0
        line_ok = (s.hatch == 'A' and any(g.name == 'hatch_a' for g in s.online_groups())) or (s.hatch == 'B' and s.hatch_b_online)
        if not line_ok: return 0
        if not hasattr(s, 'delivered') or s.delivered.get('_c') != c: s.delivered = {'_c': c}
        ph = phase_of(t % CYCLE)
        if ph not in QU['hatch']['openPhases'] or ph not in s.delivery_window(): return 0
        m = s.hatch_mult(ph)
        budget = QU['hatch']['itemsPerSec']; moved = 0
        reserve = {}
        if s.job is None and s.queue:
            # a night deliverer has finished building by Dusk and only protects the next job; a day deliverer builds first
            for j in (s.queue if s.P.get('hatch', 'night') == 'day' else s.queue[:1]):
                for k, v in j.cost.items(): reserve[CK[k]] = reserve.get(CK[k], 0) + v
        for item, need in q.items():
            left = need - s.delivered.get(item, 0)
            if left <= 1e-9 or budget <= 0: continue
            n = min(left/m, budget, max(0, s.stock[item] - reserve.get(item, 0)))
            s.stock[item] -= n; s.delivered[item] = s.delivered.get(item, 0) + n*m; budget -= n; moved += n
        s.moving_item = next((i for i, need in q.items() if s.delivered.get(i, 0) < need - 1e-9), None)
        return moved

    def set_flows(s, G, ore, plates, calc, lime, tal, moved, roles):
        routes = s.all_routes()
        byc = {}
        for r in routes:
            if r.cargo: byc.setdefault(r.cargo, []).append(r)
        rate = {'ferrite_ore': ore, 'plate': plates, 'calcite': calc, 'lime': lime, 'tallow': tal, 'quota': moved,
                'gear': roles.count('gear')/GEAR_S, 'wire': roles.count('wire')*WIRE_OUT/WIRE_S, 'c7': roles.count('c7')/C7_S,
                'mixed': roles.count('c7')*(C7['in']['gear'] + C7['in']['lime'] + C7['in']['tallow'])/C7_S}
        for cg, rs in byc.items():
            live = [r for r in rs if r.ends != 'dead_end']
            for r in rs:
                if r.ends == 'dead_end': r.flow = B['hab']['portRate'] if s.stock['plate'] > 0 else 0
                else: r.flow = rate.get(cg, 0)/max(1, len(live))
        for r in routes:
            if not r.cargo: r.flow = 0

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
                   'out_at_start': s.cycle_stats[c]['out'], 'inside': s.P['night'] == 'hide', 'quota_hits': 0, 'glimpse': False, 'setpiece': c == 1, 't0': c*CYCLE - CYCLE + T_NIGHT}
        s.last_peak = peak
        if peak == 'visitor': s.visitor_seen = True; s.last_visitor_night = c
        if not s.visitor_seen and c == DIR['glimpseIfNoVisitorByNight']: s.night['glimpse'] = True; s.visitor_seen = True

    def night_step(s, t, nt, c, r):
        N = s.night
        in_bu = nt in N['slots'] and N['bu_spent'] < N['bu_cap']
        if (in_bu or nt in N['aft']) and N['budget'] > 0:
            elig = {}
            allowed = DIR['night1']['minors'] if c == 1 else [e['id'] for e in EV['events'] if e['class'] == 'minor']
            for eid in allowed:
                e = EVD[eid]
                if e['cost'] > N['budget'] or TIERS.index(e['minTier']) > TIERS.index(N['tier']): continue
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
                lose = min(EVD['feeders']['act']['itemsPerSecByTier'][tier_i], rt.flow)
                s.lose(rt, lose); f['eaten'] += lose
        # graze: the dark eats from unlit moving cargo belts
        gz = EV['graze']['perDarkTilePerSecByTier'][tier_i]
        if gz > 0:
            for rt in s.all_routes():
                if rt.cargo and rt.flow > 0:
                    d = rt.dark_tiles(t, r)
                    if d > 0: s.lose(rt, min(rt.flow, d*gz)); N['grazed'] = N.get('grazed', 0) + min(rt.flow, d*gz)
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
            N['feeders'].append({'route': rt, 'until': t + dur, 'eaten': 0.0})
            s.L(t, f"feeders on {rt.name} ({rt.cargo}, {rt.dark_tiles(t, r):.0f} dark tiles, {rt.flow:.1f} items/s)")
            if rt.cargo == 'quota': N['quota_hits'] += 1
            return True
        if eid == 'knocking':
            KT = EVD['knocking']['target']
            cands = [((KT['quotaWeight'] if rt.cargo == 'quota' else 1)*(KT['darkZoneWeight'] if rt.dark_zone else 1)*(s.work(rt) + 0.01), rt)
                     for rt in routes if rt.lamps_on(t) > 0 and rt.ends not in KT['ignoreEnds'] and (rt.cargo or rt.group.cluster_route is rt)]
            if not cands: N['events'].append('knock_hab'); return True
            rt = max(cands, key=lambda x: x[0])[1]
            rt.severed.append(t + EVD['knocking']['telegraph']['sec']); s.request_repair(rt, t + EVD['knocking']['telegraph']['sec'])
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
        if getattr(rt.group, 'cluster_route', None) is rt: return rt.group.n_mach*EVD['knocking']['target']['clusterItemsPerSecPerMachine']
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
        item = {'ferrite_ore': 'plate', 'plate': 'plate', 'calcite': 'lime', 'lime': 'lime', 'tallow': 'tallow', 'gear': 'gear', 'wire': 'wire', 'c7': 'c7', 'mixed': 'lime'}.get(rt.cargo)
        k = KL_OUT if rt.cargo == 'calcite' else 1
        if rt.cargo == 'quota':
            it = getattr(s, 'moving_item', None)
            if it and hasattr(s, 'delivered'):
                s.delivered[it] = max(0, s.delivered.get(it, 0) - n*s.hatch_mult('night'))
        else:
            s.stock[item] = max(0, s.stock[item] - n*k)
        N['lost'] += n
        if rt.ends in EV['sated']['countsRoutesEnding']: N['lost_consumer'] += n

    def margin_parts(s, c):
        """Quota slack per item: (credit delivered + free Stock at the profile's own pay rate) / quota - 1. Free = Stock minus the next cycle's reference build."""
        q = s.quota_for(c)
        if not q: return {}
        dl = getattr(s, 'delivered', {}) if getattr(s, 'delivered', {}).get('_c') == c else {}
        nxt = REF_COSTS.get(c+1, {}); mult = 1.0 if s.P.get('hatch', 'night') == 'day' else QU['hatch']['nightPayMult']
        return {i: (dl.get(i, 0) + max(0, s.stock[i] - nxt.get({'plate': 'P', 'gear': 'G', 'lime': 'L', 'wire': 'W'}.get(i, '-'), 0))*mult)/v - 1 for i, v in q.items()}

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
                if c <= QU['termination']['appliesCycles'][1] and s.misses >= QU['termination']['consecutiveMisses']: s.terminated = True
                if c > CFG['cycles'] and QU['sandbox']['onMiss'] == 'concern_silent': s.silent = True
            res = {'met': met, 'margin': margin, 'items': item_m}
        if c == 2: s.hatch = 'B'
        # growth workload for this cycle
        st = s.cycle_stats[c]
        dawn_seeds = math.floor(s.A/GR['dawnSeedsPerAttention'])
        work = st['seeds_day']*growth_cost('day', s.A) + (st['seeds_night'] + dawn_seeds)*growth_cost('night', s.A)
        s.nights.append({'c': c, 'A': N['A'], 'tier': N['tier'], 'tp': N['tp'], 'peak': N['peak'], 'spent': N['spent'], 'events': N['events'],
                         'lost': N['lost'], 'lost_consumer': N['lost_consumer'], 'out_cycle': st['out'], 'out_night': out_night, 'sated': sated,
                         'quota': res, 'work': work/DAY, 'eff': st['eff'], 'brown': st['brown'], 'quota_hits': N['quota_hits'],
                         'glimpse': N['glimpse'], 'setpiece': N['setpiece'], 'tallow_drills': s.tallow_drills(), 'burners': s.burners,
                         'stock_tallow': s.stock['tallow'], 'severed_end': sum(len(r.severed) for r in s.all_routes()),
                         'log': N['log'], 'build': st.get('build', 0)/DAY, 'plates': st['plates'], 'grazed': N.get('grazed', 0), 'held_sec': N.get('held_sec', 0), 'starve': st.get('starve', 0),
                         'fab': st.get('fab', 0), 'unattended': N.get('unattended', 0), 'delivered': {k: v for k, v in getattr(s, 'delivered', {}).items() if k != '_c'},
                         'stock': {k: round(v) for k, v in s.stock.items()}, 'quota_items': q, 'A_end': s.A, 'feeders_eaten': sum(f['eaten'] for f in N['feeders'])})
        s.night = None

class _Delay:
    def __init__(s, sec): s.cost = {}; s.time = sec; s.n_lamps = 0

def self_deplete(drills, amount):
    if not drills or amount <= 0: return
    per = amount/len(drills)
    for d in drills: d['left'] -= per

def weighted(rng, w):
    items = list(w.items()); tot = sum(v for _, v in items)
    x = rng.random()*tot
    for k, v in items:
        x -= v
        if x <= 0: return k
    return items[-1][0]

def _ref_costs():
    """Construction cost of each cycle's reference plan (used for reserves and starting Stock)."""
    w = World.__new__(World)
    w.P = SP['profiles']['reference']; w.groups = []; w.used_spots = {'ta_1'}; w.burners = 2; w.queue = []; w.job = None
    pre = Group({'group': 'prebuilt', 'machines': [['drill', 1, None, ['ta_1']]], 'routes': [], 'cluster': None}, 0)
    pre.routes = [Route('hab.perimeter', None, None, None, 'hab', pre, length=14)]; pre.routes[0].lamps = 2
    w.groups.append(pre)
    out = {}
    for c in range(1, CFG['cycles']+1):
        jobs = World.plan_cycle(w, c); tot = {}
        for j in jobs:
            addc(tot, j.cost); w.groups.append(j); w.burners += getattr(j, 'burners', 0)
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
