"""Scale quota items toward the reference profile's target margin (damped), then the harness checks every other profile.
v5: the reference deliverer is paid nightPayMult, so its target margin is (1 + calibrationTargets.reference) * nightPayMult - 1.
Quotas are also capped from above by day viability: after any run, run_all.py I16 (a Day-only deliverer still meets every quota) must stay green; if it does not, lower the quotas by hand.
Run by hand while tuning; never run by run_all.py. Prints the before/after values."""
import json, os, importlib, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
P = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'data', 'quotas.json')
T = json.load(open(os.path.join(os.path.dirname(P), 'sim_profiles.json')))['sim']['calibrationTargets']
T = dict(T, reference=(1 + T['reference'])*json.load(open(P))['hatch']['nightPayMult'] - 1)
for it in range(int(sys.argv[1]) if len(sys.argv) > 1 else 4):
    import sim; importlib.reload(sim)
    ref = {n['c']: n for n in sim.run_profile('reference').nights}
    Q = json.load(open(P))
    for q in Q['quotas']:
        c = q['cycle']
        for item, v in q['items'].items():
            m = ref[c]['quota']['items'][item]
            f = ((1+m)/(1+T['reference']))**T['damping']
            q['items'][item] = max(10, int(round(v*f/10))*10)
    json.dump(Q, open(P, 'w'), indent=1)
    print(it, [(q['cycle'], q['items']) for q in Q['quotas']])
