"""Schema and cross-reference check for gdd/data/*.json. Returns a list of (name, ok, detail)."""
import json, os
DATA = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'data')
def load(n):
    with open(os.path.join(DATA, n)) as f: return json.load(f)

def check():
    S = load('schema.json'); E = S['enums']; R = S['required']
    B = load('buildings.json'); EV = load('events.json'); M = load('map.json'); Q = load('quotas.json')
    T = load('tech.json'); TX = load('text.json'); SP = load('sim_profiles.json')
    errs = []
    def need(obj, kind, label):
        for f in R[kind]:
            if f not in obj: errs.append(f"{label}: missing field '{f}'")
    def enum(val, kind, label):
        vals = val if isinstance(val, list) else [val]
        for v in vals:
            if v not in E[kind]: errs.append(f"{label}: '{v}' not in enum {kind}")
    bid = {b['id'] for b in B['buildings']}; rid = {r['id'] for r in B['recipes']}; tid = {n['id'] for n in T['nodes']}
    for b in B['buildings']:
        if b.get('prebuilt'): b = dict(b, buildSec=None)
        need(b, 'building', f"building {b['id']}"); enum(b['kind'], 'kind', f"building {b['id']}.kind")
        if 'fuelSource' in b: enum(b['fuelSource'], 'fuelSource', f"building {b['id']}.fuelSource")
        if 'throttle' in b: enum(b['throttle'], 'throttle', f"building {b['id']}.throttle")
        if 'validOn' in b: enum(b['validOn'], 'resource', f"building {b['id']}.validOn")
        if 'unlock' in b and b['unlock'] not in tid: errs.append(f"building {b['id']}: unlock {b['unlock']} not in tech.json")
        for r in b.get('recipes', []):
            if r not in rid: errs.append(f"building {b['id']}: recipe {r} undefined")
    for r in B['recipes']:
        if 'unlock' in r and r['unlock'] not in tid: errs.append(f"recipe {r['id']}: unlock {r['unlock']} not in tech.json")
    for n in T['nodes']:
        for k, v in n['unlocks'].items():
            if (k == 'building' and v not in bid) or (k == 'recipe' and v not in rid): errs.append(f"tech {n['id']}: unlocks unknown {k} {v}")
        for r in n['requires']:
            if r not in tid: errs.append(f"tech {n['id']}: requires unknown {r}")
    evid = {e['id']: e for e in EV['events']}
    for e in EV['events']:
        L = f"event {e['id']}"; need(e, 'event', L)
        enum(e['class'], 'eventClass', L+'.class'); enum(e['minTier'], 'tier', L+'.minTier'); enum(e['target']['rule'], 'targetRule', L+'.target.rule')
        enum(e['fallback'], 'fallback', L+'.fallback'); enum(e['repelledBy'], 'repeller', L+'.repelledBy'); enum(e['counters'], 'counter', L+'.counters')
        if 'offWhen' in e['act']: enum(e['act']['offWhen'], 'offWhen', L+'.act.offWhen')
        if 'banish' in e['act']: enum(e['act']['banish'], 'banish', L+'.act.banish')
        if 'ignoreEnds' in e['target']: enum(e['target']['ignoreEnds'], 'ends', L+'.target.ignoreEnds')
        if 'reachWhenPlayerOn' in e['act']: enum(e['act']['reachWhenPlayerOn'], 'lightLevel', L+'.act.reachWhenPlayerOn')
    D = EV['director']
    for tier, w in D['peakWeightsByTier'].items():
        enum(tier, 'tier', 'director.peakWeightsByTier')
        for k in w:
            if k not in evid or evid[k]['class'] not in ('peak', 'minor'): errs.append(f"director.peakWeightsByTier.{tier}: {k} cannot be a peak")
            elif list(E['tier']).index(evid[k]['minTier']) > list(E['tier']).index(tier): errs.append(f"director.peakWeightsByTier.{tier}: {k} minTier {evid[k]['minTier']} above tier")
    for k in D['night1']['minors']:
        if evid.get(k, {}).get('class') != 'minor': errs.append(f"director.night1.minors: {k} is not a minor event")
    if evid.get(D['night1']['peak'], {}).get('class') not in ('minor', 'peak'): errs.append("director.night1.peak unknown")
    if evid.get(D['night1']['setPiece']['event'], {}).get('class') != 'set_piece': errs.append("director.night1.setPiece is not a set_piece")
    enum(EV['attention']['nightGainPhases'], 'phase', 'attention.nightGainPhases'); enum(EV['attention']['decay']['phases'], 'phase', 'attention.decay.phases')
    enum(EV['graze']['phases'], 'phase', 'graze.phases'); enum(EV['nightHold']['phases'], 'phase', 'nightHold.phases'); enum(EV['nightHold']['minTier'], 'tier', 'nightHold.minTier')
    enum(EV['sated']['countsRoutesEnding'], 'ends', 'sated.countsRoutesEnding'); enum(EV['dayHold']['minTier'], 'tier', 'dayHold.minTier'); enum(EV['dayHold']['zones'], 'zone', 'dayHold.zones')
    enum([p['id'] for p in EV['cycle']['phases']], 'phase', 'cycle.phases'); enum(Q['hatch']['openPhases'], 'phase', 'quotas.hatch.openPhases'); enum(Q['hatch']['nightPayPhases'], 'phase', 'quotas.hatch.nightPayPhases')
    if not set(Q['hatch']['nightPayPhases']) <= set(Q['hatch']['openPhases']): errs.append('quotas.hatch.nightPayPhases must be open phases')
    if not Q['hatch']['nightPayMult'] > 1: errs.append('quotas.hatch.nightPayMult must exceed 1')
    for pn, pv in SP['profiles'].items():
        if pv.get('hatch', 'night') not in ('night', 'day'): errs.append(f'profile {pn}: hatch must be night or day')
    if len(EV['graze']['perDarkTilePerSecByTier']) != len(E['tier']): errs.append("graze.perDarkTilePerSecByTier must have one value per tier")
    for e in EV['events']:
        v = e['act'].get('itemsPerSecByTier')
        if v is not None and len(v) != len(E['tier']): errs.append(f"event {e['id']}: itemsPerSecByTier needs one value per tier")
    # text references
    def text_exists(ref):
        parts = ref.split('.'); node = TX
        if parts[0] == 'onboarding': return any(x['id'] == '.'.join(parts[1:]) for x in TX['onboarding'])
        for p in parts:
            if isinstance(node, dict) and p in node: node = node[p]
            else: return False
        return True
    for ref in (D['unattended']['teletype'], EV['nightHold']['teletype']):
        if not text_exists(ref): errs.append(f"text reference {ref} missing in text.json")
    for q in Q['quotas']:
        need(q, 'quota', f"quota {q['cycle']}")
        enum(list(q['items']), 'cargo', f"quota {q['cycle']}.items")
        if q['note'] not in TX['quota']: errs.append(f"quota {q['cycle']}: note {q['note']} missing in text.json")
    # map
    zones = {z['id'] for z in M['zones']}; enum(sorted(zones), 'zone', 'map.zones')
    spots = {s['id']: s for s in M['spots']}
    for s in M['spots']: enum(s['resource'], 'resource', f"spot {s['id']}")
    def check_group(g, label):
        for typ, n, recipe, sids in g['machines']:
            if typ not in bid: errs.append(f"{label}: unknown building {typ}")
            if typ == 'assembler': enum(recipe, 'recipeRole', f"{label}.recipe")
            if typ == 'drill':
                if len(sids) != n: errs.append(f"{label}: {n} drills but {len(sids)} spots")
                for sid in sids:
                    if sid not in spots: errs.append(f"{label}: unknown spot {sid}")
        for r in g['routes']:
            need(r, 'route', f"{label} route"); enum(r['cargo'], 'cargo', f"{label}.cargo"); enum(r['ends'], 'ends', f"{label}.ends")
    used = []
    built_groups = set()
    for c, groups in M['referenceBuild']['cycles'].items():
        for g in groups:
            if g.get('sharesRoutesWith') and g['sharesRoutesWith'] not in built_groups:
                errs.append(f"{g['group']}: shared routes must belong to an earlier build group")
            built_groups.add(g['group'])
            check_group(g, f"referenceBuild.{c}.{g['group']}")
            used += [sid for typ, n, rc, sids in g['machines'] if typ == 'drill' for sid in sids]
    for name, p in SP['profiles'].items():
        for g in p.get('extras', []): check_group(g, f"profile {name}.{g['group']}")
        if p['night'] not in ('defend', 'hide'): errs.append(f"profile {name}: night must be defend|hide")
        for ph in p.get('idlePhases', []): enum(ph, 'phase', f"profile {name}.idlePhases")
    dup = {s for s in used if used.count(s) > 1}
    if dup: errs.append(f"referenceBuild uses spots twice: {sorted(dup)}")
    pre = [x for x in M['prebuilt'] if x['id'] == 'drill']
    for x in pre:
        if x['spot'] in used: errs.append(f"prebuilt drill spot {x['spot']} reused by referenceBuild")
    for x in M['prebuilt']:
        if x['id'] not in bid and x['id'] != 'belt_path': errs.append(f"prebuilt: unknown building {x['id']}")
    # UI layout rules
    U = load('ui.json'); W, H = U['frame']
    def inside(r): return r[0] >= 0 and r[1] >= 0 and r[0] + r[2] <= W and r[1] + r[3] <= H
    def overlap(a, b): return a[0] < b[0] + b[2] and b[0] < a[0] + a[2] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3]
    for mode in ('walkModeHud', 'buildModeHud'):
        rects = {k: v for k, v in U[mode].items() if isinstance(v, list) and len(v) == 4 and all(isinstance(x, (int, float)) for x in v)}
        for k, r in rects.items():
            if not inside(r): errs.append(f"ui.{mode}.{k} outside the frame")
            if min(r[2], r[3]) < U['minTouch'] and k not in ('stickZone',): errs.append(f"ui.{mode}.{k} smaller than minTouch")
        if mode == 'buildModeHud':
            ks = list(rects)
            for i in range(len(ks)):
                for j in range(i+1, len(ks)):
                    if overlap(rects[ks[i]], rects[ks[j]]): errs.append(f"ui.buildModeHud: {ks[i]} overlaps {ks[j]}")
        else:
            if overlap(rects['mapButton'], rects['stickZone']): errs.append("ui.walkModeHud: mapButton inside the stick zone")
            if abs(rects['stickZone'][2] - U['input']['stickZoneFraction']*W) > 1: errs.append("ui.walkModeHud.stickZone width != stickZoneFraction x frame")
    # Suture: walk buttons are a 2x2 grid. The old arc is not a layout.
    if 'buttonArc' in U['input']: errs.append("ui.input.buttonArc was replaced by input.buttonGrid")
    grid = U['input'].get('buttonGrid')
    if not isinstance(grid, dict):
        errs.append("ui.input.buttonGrid missing")
    else:
        for key in ('layout', 'buttons', 'buttonPt', 'knobPt', 'pitchPt', 'minGapPt'):
            if key not in grid: errs.append(f"ui.input.buttonGrid.{key} missing")
        if grid.get('buttons') != ['context', 'tool', 'sprint', 'build']:
            errs.append("ui.input.buttonGrid.buttons must be context, tool, sprint, build")
        if grid.get('buttonPt') != U['minTouch']: errs.append("ui.input.buttonGrid.buttonPt must equal minTouch")
        pitch, button, gap = grid.get('pitchPt'), grid.get('buttonPt'), grid.get('minGapPt')
        if not all(isinstance(n, (int, float)) and not isinstance(n, bool) for n in (pitch, button, gap)) or pitch - button < gap:
            errs.append("ui.input.buttonGrid pitch must leave at least minGapPt between hit rects")
        walk = U['walkModeHud']
        keys = ('buildButton', 'sprintButton', 'toolButton', 'contextButton')
        if not all(isinstance(walk.get(k), list) and len(walk[k]) == 4 for k in keys):
            errs.append("ui.walkModeHud is missing a 2x2 grid button")
        elif isinstance(button, (int, float)) and isinstance(pitch, (int, float)):
            build_r, sprint_r, tool_r, context_r = (walk[k] for k in keys)
            for name, rect in zip(keys, (build_r, sprint_r, tool_r, context_r)):
                if rect[2] != button or rect[3] != button: errs.append(f"ui.walkModeHud.{name} is not a buttonPt square")
            def near(a, b): return abs(a - b) < 0.01
            on_pitch = (near(sprint_r[0] - build_r[0], pitch) and near(sprint_r[1], build_r[1])
                        and near(context_r[0] - tool_r[0], pitch) and near(context_r[1], tool_r[1])
                        and near(tool_r[1] - build_r[1], pitch) and near(tool_r[0], build_r[0])
                        and near(context_r[0], sprint_r[0]) and near(context_r[1] - sprint_r[1], pitch))
            if not on_pitch: errs.append("ui.walkModeHud buttons are not a 2x2 grid on buttonGrid.pitchPt")
    if not isinstance(U.get('gutter'), (int, float)) or isinstance(U.get('gutter'), bool) or U['gutter'] <= 0:
        errs.append("ui.gutter must be > 0")
    if not isinstance(U.get('minLabelPt'), (int, float)) or isinstance(U.get('minLabelPt'), bool) or U['minLabelPt'] < 11:
        errs.append("ui.minLabelPt must be at least 11")
    if U['buildModeRules']['stickWhileToolSelected']: errs.append("ui.buildModeRules: the stick must be off while a tool is selected")
    import sim
    errs.extend(sim.profile_route_problems())
    return errs

if __name__ == '__main__':
    e = check()
    print('\n'.join(e) if e else 'schema OK')
