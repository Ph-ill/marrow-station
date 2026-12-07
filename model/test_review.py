"""Focused regression cases for the one-second rate model."""
import contextlib
import io
import os
from pathlib import Path
import random
import runpy
import unittest
from unittest.mock import patch

import sim


def fixture(profile='reference', cycle=3, attention=55):
    w = sim.World(profile)
    w.groups.clear()
    w.A_dusk = attention
    w.cycle_stats[cycle] = dict.fromkeys(('out', 'brown', 'plates', 'extracted', 'eff', 'seeds_day', 'seeds_night'), 0)
    w.start_night(cycle)
    return w


def tick(w, offset=0, phase='night'):
    c = w.night['c']
    tc = next(a for name, a, _ in sim.PHASE_T if name == phase) + offset
    w.step((c - 1)*sim.CYCLE + tc, c, tc, phase, w.cycle_stats[c])


def build(w, name, coverage=1):
    specs = sim.MAP['referenceBuild']['cycles']
    spec = next(g for groups in specs.values() for g in groups if g['group'] == name)
    group = sim.Group(spec, w.night['c'], coverage)
    w.finish(group)
    return group


class ShipmentTests(unittest.TestCase):
    def test_limits_each_link_in_the_quota_route(self):
        w = fixture()
        rt = build(w, 'hatch_a').routes[0]
        w.stock['gear'] = 100
        for data, key, value, expected in [(sim.B['hab'], 'portRate', 2, 2),
                                           (sim.B['belt'], 'speedTilesPerSec', 1.5, 3),
                                           (sim.QU['hatch'], 'itemsPerSec', 3.5, 3.5)]:
            with self.subTest(key=key), patch.dict(data, {key: value}):
                tick(w)
                self.assertEqual(rt.flow, expected)

    def test_mixed_and_final_quota_shipments_earn_only_surviving_credit(self):
        w = fixture()
        rt = build(w, 'hatch_a').routes[0]
        w.stock.update(gear=100, wire=100)
        quota = {'gear': 1.5, 'wire': 4.5}
        with patch.object(w, 'quota_for', return_value=quota):
            with patch.object(w, 'night_step', side_effect=lambda *args: w.lose(rt, 2)):
                tick(w)
            self.assertEqual(rt.manifest, {'gear': 1, 'wire': 3})
            self.assertEqual(w.delivered, {'_c': 3, 'gear': .75, 'wire': 2.25})
            tick(w, 1)
            self.assertEqual(w.delivered, dict(quota, _c=3))
            self.assertEqual(rt.flow, 2)
            self.assertEqual(w.stock['gear'], 98.5)
            self.assertEqual(w.stock['wire'], 95.5)

    def test_loss_on_the_tick_the_quota_completes_removes_that_credit(self):
        # One physical item of each finishes the 1.5 credit order. A loss on that same
        # tick used to see no unfilled item and record the loss without removing credit.
        w = fixture()
        rt = build(w, 'hatch_a').routes[0]
        w.stock.update(gear=10, wire=10)
        quota = {'gear': 1.5, 'wire': 1.5}
        with patch.object(w, 'quota_for', return_value=quota), \
             patch.object(w, 'night_step', side_effect=lambda *args: w.lose(rt, 1)):
            tick(w)
        self.assertEqual(dict(rt.manifest), {'gear': 1, 'wire': 1})
        self.assertEqual(w.delivered, {'_c': 3, 'gear': .75, 'wire': .75})

    def test_return_cargo_without_a_belt_never_enters_stock(self):
        w = fixture()
        spot = sim.SPOTS['fe_core_1']
        spec = {'group': 'orphan', 'cluster': None,
                'machines': [['drill', 1, None, ['fe_core_1']], ['smelter', 1, None, []]],
                'routes': [{'from': spot['pos'], 'to': [38, 62], 'cargo': 'ferrite_ore', 'ends': 'machine'}]}
        group = sim.Group(spec, 1)
        w.finish(group)
        w.stock['plate'] = 100
        tick(w, phase='day')
        self.assertGreater(group.products['plate'], 0)
        tick(w, 1, 'day')
        self.assertEqual(w.stock['plate'], 100)
        self.assertTrue(any('orphan' in p and 'plate' in p for p in sim.route_problems([group])))
        self.assertEqual(sim.profile_route_problems(), [])

    def test_flows_follow_the_producing_drill_and_actual_recipe_work(self):
        w = fixture()
        core = build(w, 'core_fe')
        asm = build(w, 'asm_wire')
        core.drills[0]['left'] = 0
        core.drills[1]['left'] = .125
        w.stock['plate'] = 0
        tick(w, phase='day')
        self.assertEqual([rt.flow for rt in core.routes[:2]], [0, .125])
        self.assertEqual(core.products['plate'], .125)
        self.assertEqual(asm.routes[0].flow, 0)
        w.stock['plate'] = .25
        tick(w, 1, 'day')
        self.assertEqual(core.routes[2].flow, .125)
        self.assertEqual(asm.routes[0].manifest, {'plate': .25})
        tick(w, 2, 'day')
        self.assertEqual(asm.routes[1].manifest, {'wire': .5})

    def test_overlapping_feeders_and_graze_cannot_eat_more_than_shipped(self):
        w = fixture()
        rt = build(w, 'hatch_a').routes[0]
        rt.hab_lit = False
        rt.lamps = 0
        rt.dispatch('gear', 3.5)
        t = w.night['t0']
        for _ in range(2): self.assertTrue(w.fire('feeders', t, 3, 1))
        w.night_step(t, 0, 3, 1)
        self.assertEqual(w.night['lost_consumer'], 3.5)
        self.assertEqual(w.night['grazed'], 0)
        self.assertEqual(sum(f['eaten'] for f in w.night['feeders']), 3.5)
        self.assertEqual(rt.remaining, 0)


class ProductionTests(unittest.TestCase):
    def test_tallow_cap_limits_extraction_and_deposit_depletion(self):
        w = sim.World('reference')
        w.cycle_stats[1] = dict.fromkeys(('out', 'brown', 'plates', 'extracted', 'eff', 'seeds_day', 'seeds_night'), 0)
        w.A_dusk = 0
        w.start_night(1)
        w.stock['tallow'] = sim.B['hab']['tallowCap'] - .1
        drill = w.groups[0].drills[0]
        before = drill['left']
        tick(w, phase='day')
        stats = w.cycle_stats[1]
        self.assertEqual(stats['max_tallow'], sim.B['hab']['tallowCap'])
        self.assertAlmostEqual(before - drill['left'], stats['extracted'])
        self.assertLess(stats['extracted'], .2)
        self.assertAlmostEqual(stats['seeds_day'], stats['extracted']/sim.GR['woundSeedEveryItems'])

    def test_fuel_shortage_scales_throttled_output_and_actual_cargo(self):
        w = fixture()
        asm = build(w, 'asm_gear')
        w.burners = 3
        demand = sim.PW['hab'] + sim.PW['assembler']
        w.stock['tallow'] = demand*sim.BURN_FUEL/sim.BURN_PU/2
        tick(w, phase='day')
        self.assertAlmostEqual(w.last_r, .5)
        self.assertAlmostEqual(asm.products['gear'], .5/sim.RC['gear']['sec'])

    def test_starved_processing_machines_have_no_power_draw(self):
        w = fixture()
        core = build(w, 'core_fe')
        core.kilns = 2
        for d in core.drills: d['left'] = 0
        build(w, 'asm_gear')
        w.stock['plate'] = 0
        before = w.stock['tallow']
        tick(w, phase='day')
        self.assertAlmostEqual(before - w.stock['tallow'], sim.PW['hab']*sim.BURN_FUEL/sim.BURN_PU)

    def test_held_is_lost_work_per_machine_and_excludes_profile_idle(self):
        for profile, expected in [('reference', 2.5), ('careful', 0)]:
            with self.subTest(profile=profile):
                w = fixture(profile)
                w.burners = 10
                core = build(w, 'core_fe', coverage=.5)
                tick(w)
                self.assertEqual(core.light_frac(w.night['t0'], 1), .5)
                self.assertAlmostEqual(w.night['held_sec'], expected)

    def test_reference_reserves_match_jobs_planned_in_a_live_run(self):
        w = sim.World('reference')
        live_costs = {}
        plan = w.plan_cycle

        def record(c):
            jobs = plan(c)
            total = {}
            for job in jobs: sim.addc(total, job.cost)
            live_costs[c] = total
            return jobs

        with patch.object(w, 'plan_cycle', side_effect=record): w.run()
        self.assertEqual(sim.REF_COSTS, live_costs)


class DirectorTests(unittest.TestCase):
    def test_knocking_warns_then_severs_seeds_and_adds_to_pruning(self):
        w = fixture()
        rt = build(w, 'hatch_a').routes[0]
        rt.dispatch('gear', 4)
        t = w.night['t0']
        lamps = rt.lamps_on(t)
        self.assertTrue(w.fire('knocking', t, 3, 1))
        warning = sim.EVD['knocking']['telegraph']['sec']
        tick(w, warning - 1)
        self.assertEqual(rt.lamps_on(t + warning - 1), lamps)
        self.assertEqual(w.night['event_seeds'], 0)
        tick(w, warning)
        self.assertEqual(rt.lamps_on(t + warning), lamps - 1)
        self.assertEqual(w.night['event_seeds'], sim.GR['eventSeeds']['knocking'])
        rt.hab_lit = False
        rt.lamps = 0
        rt.dispatch('gear', 1)
        self.assertTrue(w.fire('feeders', t + warning, 3, 1))
        rt.clear()
        self.assertFalse(w.fire('feeders', t + warning + 1, 3, 1))
        expected = sum(sim.GR['eventSeeds'][k] for k in ('feeders', 'knocking'))
        self.assertEqual(w.night['event_seeds'], expected)
        w.A = 0
        with patch.object(sim, 'growth_cost', return_value=1):
            w.dawn(3)
        self.assertAlmostEqual(w.nights[-1]['work']*sim.DAY, expected)

    def test_minor_must_fit_remaining_buildup_but_can_spend_in_aftermath(self):
        w = fixture()
        n = w.night
        n.update(bu_cap=3, bu_spent=2, slots=[10], aft=[15], budget=5)
        with patch.dict(sim.EV, events=[sim.EVD['feeders']]), patch.object(w, 'fire', return_value=True) as fire:
            w.night_step(n['t0'] + 10, 10, 3, 1)
            fire.assert_not_called()
            self.assertEqual(n['bu_spent'], 2)
            w.night_step(n['t0'] + 15, 15, 3, 1)
            self.assertEqual(fire.call_args.args[0], 'feeders')
            self.assertEqual(n['budget'], 3)

    def test_hab_knock_fires_only_at_scheduled_time_and_location(self):
        piece = sim.DIR['night1']['setPiece']
        for profile, in_light, expected in [('reference', False, 0), ('reference', True, 1), ('hide_inside', False, 1)]:
            w = fixture(profile, cycle=1)
            w.P = dict(w.P, night1InHabLight=in_light)
            for nt in range(piece['atSec'] + 2):
                w.night_step(w.night['t0'] + nt, nt, 1, 1)
            self.assertEqual(w.night['events'].count(piece['event']), expected)
            self.assertEqual(w.night['setpiece'], piece['atSec'] if expected else None)


class ReviewRound2Tests(unittest.TestCase):
    def test_unpowered_floor_applies_to_every_drill_and_only_in_a_blackout(self):
        floor = sim.B['drill']['unpowered']['speedMult']

        def blackout(fuel):
            w = fixture()
            w.burners = 1
            w.stock['tallow'] = fuel
            ore = build(w, 'core_fe')
            # The prebuilt drill is cleared by the fixture, so put a tallow drill back on the same group.
            ore.drills.append({'res': 'tallow', 'left': 1e6, 'spot': 'tal', 'vein': 1e6, 'route': ore.routes[0]})
            before = {id(d): d['left'] for d in ore.drills}
            tick(w, phase='day')
            taken = {}
            for d in ore.drills:
                taken[d['res']] = taken.get(d['res'], 0) + before[id(d)] - d['left']
            return taken, w.last_r, sum(d['res'] == 'ferrite_ore' for d in ore.drills)

        zero, r0, ore_drills = blackout(0)
        self.assertEqual(r0, 0)
        self.assertAlmostEqual(zero['ferrite_ore'], sim.DRATE*floor*ore_drills)
        self.assertAlmostEqual(zero['tallow'], sim.DRATE*floor)
        partial, r, _ = blackout(0.05)
        self.assertGreater(r, 0)
        self.assertLess(r, floor)
        self.assertAlmostEqual(partial['ferrite_ore'], sim.DRATE*r*ore_drills)
        self.assertAlmostEqual(partial['tallow'], sim.DRATE*r)

    def test_colocated_assembler_does_not_mint_plates_from_hab_stock(self):
        spec = next(g for g in sim.SP['profiles']['greedy']['extras'] if g['group'] == 'x_sb34')
        w = fixture()
        w.burners = 40
        w.stock['tallow'] = 40
        plates = w.stock['plate']
        g = sim.Group(spec, 1, 1)
        w.finish(g)
        self.assertNotIn(('machine', 'plate'), g.connections)
        self.assertEqual(sim.route_problems([g]), [])
        tick(w, phase='day')
        self.assertEqual(w.stock['plate'], plates)
        self.assertGreater(g.products['plate'], 0)
        self.assertNotIn('gear', g.products)
        tick(w, phase='day')
        self.assertGreaterEqual(w.stock['plate'], plates)
        self.assertGreater(g.products['gear'], 0)

    def test_assembler_without_an_inlet_or_local_production_is_a_route_problem(self):
        spec = {'group': 'naked', 'cluster': [38, 61],
                'machines': [['assembler', 1, 'gear', []]],
                'routes': [{'from': [38, 61], 'to': [49, 55], 'cargo': 'gear', 'ends': 'hab'}]}
        g = sim.Group(spec, 1, 1)
        w = fixture()
        w.finish(g)
        self.assertTrue(any('no plate inlet' in p for p in sim.route_problems([g])))

    def test_day_hold_halves_a_ribs_group_and_records_the_withheld_part(self):
        def run(attention, name):
            w = fixture()
            w.A = attention
            w.burners = 30
            w.stock['tallow'] = 40
            g = build(w, name)
            tick(w, phase='day')
            return sum(g.products.values()), w.cycle_stats[w.night['c']].get('day_held', 0)

        ribs, held = run(50, 'ribs_1')
        full, held_low = run(0, 'ribs_1')
        open_ground, _ = run(50, 'core_fe')
        open_full, _ = run(0, 'core_fe')
        self.assertAlmostEqual(ribs, full*sim.EV['dayHold']['rateMult'])
        self.assertGreater(held, 0)
        self.assertEqual(held_low, 0)
        self.assertAlmostEqual(open_ground, open_full)

    def test_the_cap_bites_only_when_it_cuts_an_inlet_that_still_has_tallow(self):
        w = sim.World('reference')
        w.stock['tallow'] = sim.B['hab']['tallowCap']
        w.burners = 0
        w.A_dusk = 0
        w.cycle_stats[1] = dict.fromkeys(('plates', 'out', 'extracted', 'eff', 'seeds_day', 'seeds_night', 'grazed', 'held_sec', 'starve', 'brown', 'cap_bites', 'max_tallow', 'tallow_drills'), 0)
        w.start_night(1)
        self.assertGreater(w.groups[0].drills[0]['left'], 0)
        tick(w, phase='day')
        self.assertGreater(w.cycle_stats[1]['cap_bites'], 0)
        self.assertTrue(sim.cap_limited(w.cycle_stats[1]))

        held = fixture()
        held.burners = 10
        held.stock['tallow'] = 10
        build(held, 'core_fe', coverage=0.5)
        tick(held)
        self.assertFalse(sim.cap_limited(held.cycle_stats[held.night['c']]))
        self.assertGreater(held.night['held_sec'], 0)

    def test_the_gland_tap_speeds_drills_without_raising_power_or_noise(self):
        def measure(tapped):
            w = fixture()
            w.tapped = tapped
            w.burners = 30
            w.stock['tallow'] = 40
            # Day decay would otherwise pin a fresh world to the floor and hide the extraction term.
            w.A = 20
            before = w.A
            g = build(w, 'core_fe')
            tick(w, phase='day')
            return g.products['plate'], 40 - w.stock['tallow'], w.A - before

        plates, burned, gain = measure(False)
        tapped, burned_tap, gain_tap = measure(True)
        self.assertAlmostEqual(tapped, plates*sim.BR['glandTap']['productionSpeedMult'])
        self.assertAlmostEqual(burned_tap, burned)
        extra = tapped - plates
        self.assertAlmostEqual(gain_tap - gain, sim.ATT['kExtraction']*extra/60)

    def test_a_night_seed_can_be_young_and_dawn_extraction_counts_as_night(self):
        seen = []
        def spy(self, a, b):
            seen.append((a, b))
            return a
        sim._GT.clear()
        try:
            with patch.object(random.Random, 'randint', spy):
                cost = sim.growth_cost('night', 0)
            self.assertTrue(seen)
            self.assertTrue(all(bounds == (0, sim.CYCLE - sim.T_DUSK) for bounds in seen))
            self.assertAlmostEqual(cost, sim.GR['pruneSec']['fuzz'])
        finally:
            sim._GT.clear()

        w = fixture()
        w.burners = 30
        w.stock['tallow'] = 40
        build(w, 'core_fe')
        tick(w, phase='dawn')
        st = w.cycle_stats[w.night['c']]
        self.assertGreater(st['seeds_night'], 0)
        self.assertEqual(st['seeds_day'], 0)

    def test_two_misses_restore_before_dawn_5_and_a_missed_quota_5_does_not(self):
        w = fixture(cycle=4)
        w.misses = 1
        w.delivered = {'_c': 4}
        w.dawn(4)
        self.assertTrue(w.terminated)

        w = fixture(cycle=5)
        w.misses = 1
        w.delivered = {'_c': 5}
        w.dawn(5)
        self.assertFalse(w.terminated)
        self.assertEqual(w.misses, 2)
        self.assertFalse(w.nights[-1]['quota']['met'])

    def test_hatch_a_stops_being_a_live_route_when_the_letter_flips(self):
        w = fixture(cycle=2)
        hatch = build(w, 'hatch_a')
        self.assertTrue(all(rt.active for rt in hatch.routes))
        w.dawn(2)
        self.assertEqual(w.hatch, 'B')
        self.assertTrue(hatch.routes)
        self.assertTrue(all(not rt.active for rt in hatch.routes))
        self.assertFalse(any(rt.group is hatch for rt in w.all_routes()))


class InvariantTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        path = Path(__file__).resolve().parent
        outputs = [path.parent/'data'/f for f in ('sim-output.txt', 'doc-refs.txt')]
        cls.before = [f.stat().st_mtime_ns for f in outputs]
        with patch.dict(os.environ, MS_SEEDS='7'), contextlib.redirect_stdout(io.StringIO()):
            cls.harness = runpy.run_path(str(path/'run_all.py'))
        cls.after = [f.stat().st_mtime_ns for f in outputs]

    def test_seed_sweep_checks_canonical_appendix_without_rewriting_outputs(self):
        self.assertEqual(self.before, self.after)
        self.assertTrue(dict((code, ok) for code, _, ok, _ in self.harness['dres'])['D2'])

    def test_tier_fixture_retains_the_exact_attention_passed_to_python_tier(self):
        nights = self.harness['nights']('careful', 7)
        for line in self.harness['text'].splitlines():
            columns = line.split()
            if columns[:1] == ['careful']:
                n = nights[int(columns[1]) - 1]
                self.assertEqual(float(columns[3]), n['A'])
                self.assertEqual(columns[2], sim.tier(n['A']))

    def test_i2_detects_an_earlier_roused_night(self):
        n = self.harness['nights']('careful', 7)[1]
        with patch.dict(n, tier='roused', A=75):
            self.assertFalse(self.harness['i2'](7)[0])

    def test_i4_detects_a_transient_cap_violation(self):
        st = self.harness['runs']['reference', 7].cycle_stats[2]
        with patch.dict(st, max_tallow=sim.B['hab']['tallowCap'] + .01):
            self.assertFalse(self.harness['i4'](7)[0])

    def test_i11_detects_early_termination_despite_later_success(self):
        w = self.harness['runs']['sandbox', 7]
        with patch.object(w, 'terminated', True):
            self.assertFalse(self.harness['i11'](7)[0])
