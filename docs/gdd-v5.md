# MARROW STATION: Game Design Document v5 (working title)

*Status: v5, Dec 7 2026. v4 plus Phill's answers to the §15.2 questions, now recorded as decisions. One of them changed the design: the Hatch is open all day and pays a premium at night. Camera and art style are also settled. Section numbers are unchanged from v4. Finding IDs are logged in `author-notes.md`.*

---
## 0. How to read this doc
- **Phill (about 15 min):** §1, §3, §5, §13, §15.2 (your decisions).
- **Implementer:** all of it, plus `gdd/data/` and `gdd/model/`.
- **The data contract.**
  - `gdd/data/` is the single source of truth for every tunable and ships as `Resources/Content/*.json`.
  - This doc points at tunables as `[[file.path]]`, e.g. [[events.attention.nightGainMult]]; `#id` picks a list entry by id (or cycle), e.g. [[buildings.buildings#hab.tallowCap]]. `data/doc-refs.txt` lists each with its current value.
  - Prose quotes numbers only from the harness output (Appendix A) and as test thresholds in §14.
- **The harness.** `python3 model/run_all.py` runs the MVP for 9 player profiles on 3 seeds, checks 17 design invariants and the data schema, checks that every `[[ref]]` here resolves and that Appendix A matches its output byte for byte, and prints PASS/FAIL. CI runs it on every push.
- **Tuning values are starting hypotheses. The invariants in §6.3 are the contract.** Retune freely; if the harness stays green, the design still holds. If an invariant has to change, that is a design change and goes in §16 (v5 changed I1's bands, see §16).
- Priority when sources disagree: **data > harness > this doc**. Cut content lives in `later.md`.

---
## 1. Pitch

### 1.1 Logline
A top-down automation game on a planet that is alive. Every drill is a wound, every lamp is power the factory wants, and at night something comes to collect.

### 1.2 Vision
Factorio's satisfaction inside Darkwood's dread, as one system: **the more your factory takes, and the more of it runs after dark, the more the planet notices, and the dark goes after exactly what you can't afford to lose.** You never fight it with guns. You manage light, noise, tallow and greed.

**Stance:** *the dark always comes; how much of it is your fault is up to you.* Every player meets every MVP event by Night 4 (the Visitor at least as a glimpse). A greedy player meets them sooner, louder and more often, and pays for it in lost output (Appendix A, invariants I2 and I8).

### 1.3 Synopsis
You're **Relief Operator 9**, sent by a cheerful, faceless employer, **the Concern**, to restart Marrow Station after its crew went silent. By day you walk the site with a flashlight, put drills on pulsing veins, run belts into the **Hab** (shelter and stockpile), and feed burners with tallow. The **Remittance Hatch** takes the quota all day, but anything sent after the Dusk siren counts for half as much again, so the efficient shift runs your quota line through the dark, and after Night 2 the Hatch moves to the Deep rim. At night unlit belts lose cargo, dark machines stop answering, lamps die one after another, something knocks three times, and a tall shape snuffs your lamps whenever you look away. By morning the **Growth** has crept over whatever you left untended. Deep in the dark lies the **Gland**: tapping it makes your factory faster and changes how this ends.

### 1.4 Glossary
| Term | Meaning |
|---|---|
| Cycle N | Day N → Dusk N → Night N → Dawn N. Phase lengths: [[events.cycle.phases]] |
| Hab | The core: Stock, shelter (Inside), teletype, Output Ports, tallow inlet |
| Stock | The Hab's stockpile. Building costs come from Stock. Tallow in Stock is capped at [[buildings.buildings#hab.tallowCap]] |
| Lit / Dim / Dark | Tile light above [[ui.vision.lightLevels.lit]] / above [[ui.vision.lightLevels.dim]] / below that |
| Attention (A) | Hidden 0–100: how much the planet notices you. Never shown as a number |
| Tier | Dormant / Stirring / Restless / Roused at [[events.attention.tiers]] |
| Graze | The dark eating items off unlit, moving cargo belts at night (§8.7) |
| Held | A machine that stops at night because its cluster light is out (§8.7) |
| Severed | A lamp knocked out by an event. It stays dark until repaired. **Off** means the player turned it off |
| Cascade / Unattended / Sated | See §8.7, §8.5, §8.8 |
| Night premium | Quota credit for items delivered during [[quotas.hatch.nightPayPhases]] is multiplied by [[quotas.hatch.nightPayMult]] (§8.11) |
| Day-only deliverer | A player who sends the whole quota in the Day and gets no premium (harness profile `day_ref`) |

---
## 2. Pillars
Each pillar comes with a test for accepting or rejecting features.
1. **Every gain is a wound.** Extraction, speed, expansion and night work all feed the planet's reaction. *Test: if something gives more output with no added reaction, add a cost.*
2. **Light is the border.** Safety, information, production at night and the quota line all depend on light, and light costs power, which costs tallow. *Test: if it works the same in the dark as in the light, it's probably wrong.*
3. **Hear it before you see it. Show effects, hide causes.** *Test: if it shows a monster clearly, replace it with its effect.*
4. **The factory is good on its own.** Exact ratios, displayed throughput, honest machines, true telemetry on wired machines. *Test: would a Factorio player call it fair and legible?*
5. **Precise machines, vague planet.** Factory stats are numbers; planet stats are signs. In code, `Attention` is `internal` to MarrowSim, and the app sees only `PlanetSigns` (§12.1).

**Not this game:** turrets that kill, jump scares, gore showcases, inventory grind, energy timers, monetization.

---
## 3. What a night feels like: Night 3, greedy player
This is grounded in the harness's Night 3 event log for the greedy profile, seed 7 (Appendix A, "NIGHT 3 EVENT LOG"). Times are seconds into the Night. The sim ran the mechanics; the senses are written on top of them.

**Day 3, the last minute.** Your second ferrite bank in the Shallows came online at noon. It's the extra one the reference build doesn't have, and you only had lamps for half its cluster. Six tallow drills now feed the Hab, and 18 burners chug behind it. The Hatch has already moved to the Deep rim, and its line runs the length of the dark. The heartbeat in your headphones is faster than yesterday's. The Concern's teletype clatters: `THE REMITTANCE HATCH IS OPEN. PLEASE KEEP THE LINE MOVING.`

**Dusk.** The siren sounds. The Hatch has been open all day, but you held Quota 3 back: anything sent from now counts at the night rate, so the line starts moving. A at Dusk is 29.5 (Stirring). The Director has 9 TP and has already drawn tonight's peak from the Stirring weights: Knocking. You don't know that. You do know the dark south half of the new bank has already gone quiet: the dark is **holding** the machines that have no light (§8.7), and their hum just stops. The status in the info panel is honest: `Held`.

**0–30 s.** Quiet. The belts tick. Somewhere north-west, a wet sound on the far side of the Fat Fields.

**30 s.** A lamp on the Hatch line flickers three times and steadies. That line carried the quota through Dusk and the first half-minute of the night, and tomorrow it will carry more for longer. You note where it was.

**50 s.** Clicking, wet and rhythmic, from the west. **Feeders** have found the tallow belt from your newest drill: 21 unlit tiles carrying tallow toward the Hab. You only lit half of it. The clicks are the sound of burner fuel disappearing. You leave it: it's only tallow, and you've got Stock.

**Throughout.** Every unlit tile of every moving belt is **grazing**: a slow, constant loss, scaled by Tier. Nothing announces it. You'll see the total at Dawn.

**105 s.** Silence first: the ambient bed ducks. Then three knocks, slow and close, from the south: `[three knocks: S]`. **Knocking** has picked the busiest thing it can reach, the core smelters’ plate return, and gives you [[events.events#knocking.telegraph.sec]] seconds of telegraph before it Severs the outermost lamp. You're near the Hab. You run.

**125 s.** The lamp goes out while you're still on the way. Now that route has a Severed lamp, and the next one will flicker for [[events.lampCascade.flickerSec]] s before going out on the cascade timer ([[events.lampCascade.everySec]] s). You get there and kneel at the lamp ([[buildings.buildings#lamp.repair]]), your back to the dark.

**140 s.** You repair the plate-line lamp. Another lamp flickers on the tallow line.

**Dawn.** The Night Ledger: 245 items grazed, 14 eaten by Feeders, and 1,890 machine-seconds Held. The quota was met with a fat margin (+1.61, counted at the night rate), and Attention is now 51: tonight's work pushed you from Stirring to Restless. Tomorrow's peak will be drawn from the Restless weights. In the harness, the greedy player reaches Roused by Dusk 5, burns through every tallow spot, and finishes the last quota with a *smaller* margin than the reference player (Appendix A: I2, I3).

What the night was *not*: a fight. Nothing chased you. Every loss came from light you chose not to pay for.

---
## 4. Platform and constraints
- iPhone, iOS 17+, landscape and two-handed (decided Dec 7 2026, §15.2). The floor device is the iPhone 12 (A14), 844×390 pt.
- Swift, SpriteKit + GameplayKit, SwiftUI shell. Prefer maintained, permissively licensed libraries (SwiftPM) over hand-rolled code wherever they save time and implementation work. Keep MarrowSim deterministic and Linux-testable: dependencies there must be pure Swift and Linux-compatible; Apple-only libraries belong in the app/render layers. XcodeGen at build time. See [Library survey](library-survey.md).
- Offline, single player, no monetization or analytics. Sideloaded unsigned IPA from GitHub Actions.
- The MVP arc is 5 cycles. Dawn 5 at the end of cycle 5 falls at about 49 min of game time, so a playthrough is **45–60 min**.
- Headphones recommended. Captions cover all audio.

---
## 5. Core loop and forcing functions
```mermaid
flowchart LR
  subgraph DAY["DAY: expand"]
    S[Scout with the cone] --> B[Build drills, belts, smelters, lamps]
    B --> T[Tallow drills feed the Hab, burners drink from Stock]
    B --> G[Prune or burn growth]
  end
  subgraph DUSK["DUSK: decide"]
    P[Light the lines that matter, Idle what can rest] --> H[Hatch pays its night premium; quota line moves in the dark]
  end
  subgraph NIGHT["NIGHT: hold"]
    E[Director spends TP] --> R[Repair, relight, flare, watch the Visitor]
  end
  subgraph DAWN["DAWN: reckon"]
    L[Night Ledger, quota result, Scrip]
  end
  DAY --> DUSK --> NIGHT --> DAWN --> DAY
  B -. extraction + noise .-> A((Attention))
  P -. night work x3 .-> A
  A -. Dusk Tier: peak weights, TP, Graze and Hold rates .-> E
```
**Decisions the loop forces:** expand or not; run through the night or Idle; power for production or light; which lines to light and which to leave to the dark; prune or burn; go out to repair or stay Inside; tap the Gland or not.

### 5.1 Why you can't skip the night
v3 let a player wait out every night Inside at no cost. v4 removed that option with six forcing functions. v5 keeps all six, but the first is now a premium instead of a lock: the Hatch is open all day, and the night pays more. All of them are simulated. The hide-inside profile proves the combined cost of hiding (I5).

| Forcing function | Rule | Data |
|---|---|---|
| The Hatch pays more at night | Open all day, but Dusk and Night deliveries count for [[quotas.hatch.nightPayMult]] times as much, so the quota line crosses the dark every night for anyone who wants a margin | [[quotas.hatch.openPhases]], [[quotas.hatch.nightPayPhases]], [[quotas.hatch.nightPayMult]], [[quotas.hatch.itemsPerSec]] |
| Graze | Unlit moving belts lose items all night, faster at higher Tiers | [[events.graze.perDarkTilePerSecByTier]] |
| Night Hold | Machines whose cluster light is out stop at Stirring and above | [[events.nightHold.minTier]] |
| Cascade | A route with a Severed lamp warns with a flicker before losing its next lamp at an interval until repaired | [[events.lampCascade.everySec]] |
| Unattended | After a while Inside, lamp-touching events Sever instead of flicker | [[events.director.unattended]] |
| Hiding raises Attention | Being Inside at night adds A every second after a grace period | [[events.attention.perSec.insideAtNight]], [[events.attention.perSec.insideAtNightAfterSec]] |

The Visitor also stops leaving when you go Inside. It stands at the edge of the Hab's light and snuffs the lamps doing the most work (§8.6).

**Can you deliver only by day?** Yes, and it's survivable but thin. A Day-only deliverer meets every quota, but never with room to spare, because it earns no premium and has to build before it delivers (I16). The night is still clearly worth working (I15). And the pure turtle, which delivers by day and also idles production at night, misses a quota (I17). The reference build’s single Port and belt keep a big night delivery moving for most of the Dusk-to-Night window, so the quota line stays exposed (I7).

---
## 6. Greed and horror

### 6.1 How greed becomes horror
1. Attention rises with extraction and noise, and faster outside Day ([[events.attention.nightGainMult]] over [[events.attention.nightGainPhases]]).
2. The Dusk Tier sets the night: Tension Points, which peaks can be drawn, how fast the dark grazes, and whether machines are Held.
3. **Tallow is the greed ceiling.** Every burner drinks tallow from Stock ([[buildings.buildings#tallow_burner.fuelPerSecAtFullLoad]]). The map has a fixed number of tallow spots ([[map.spots]], resource `tallow`), so power, and with it lamps, is finite. A greedy base runs out of light before it runs out of ambition. It leaves lines and clusters unlit, and the dark targets exactly those (I3).
4. Events target darkness and value, not noise: Feeders go for the darkest busy belt, Knocking for the most valuable lit route (the quota line counts double), and the Visitor for whatever is doing the most work (§8.6).

### 6.2 Lever matrix
| Lever | Output | Attention | Night exposure | Counter-cost |
|---|---|---|---|---|
| Add a production group | ↑ | ↑ | more routes and clusters to light | lamps → power → tallow |
| Run through the night | ↑ | ↑↑ | machines are targets and can be Held | Idle overnight (careful profile) |
| Light everything | – | – | Graze and Hold → 0 | burners and tallow; tallow spots are finite |
| Hide Inside | – | ↑ every second | Unattended Severs, cascades, the Visitor snuffs work lamps | – |
| Burn growth | saves Day time | ↑ per tile | – | tallow |
| Tap the Gland | ×[[buildings.rules.glandTap.productionSpeedMult]] speed | +[[buildings.rules.glandTap.attention]] now, Baseline raised | Visitor eligible a Tier earlier | permanent |

### 6.3 Invariants (the contract)
Checked by `model/run_all.py` on every seed; bands and thresholds live in `data/sim_profiles.json`. Finding IDs in brackets.

| ID | Invariant |
|---|---|
| I1 | Careful, reference and greedy meet every quota inside their margin bands. v5: the v4 slack bands are multiplied by the night premium, because these profiles deliver at night [H3.1] |
| I2 | Greed gap: greedy is a Tier above careful by Dusk 4 and Roused by Dusk 5; careful is never Roused [H2.6] |
| I3 | Tallow is the designed limit: greedy fills every tallow spot, the cap bites in cycle 5, and greed earns no extra cycle-5 margin [H2.5, H2.6] |
| I4 | Closed tallow loop: careful and reference burners never starve for more than 10 s a cycle, and Stock never goes over the cap [H2.5] |
| I5 | Hiding Inside is never better than defending: higher Attention, at least 1.5× the losses, and a lower margin or a missed quota [B2.1] |
| I6 | No Sated farming: a dead-end feeding belt never pays (no margin or Attention gain), and Sated respects its cooldown [H2.2] |
| I7 | The quota line is a target: Feeders and Knocking prefer it, and profile runs record hits on it [H2.3] |
| I8 | Nights matter: the reference player loses at least 3% of a Restless+ cycle to the dark, and a hider at least 8% of a Roused cycle [B2.1] |
| I9 | Pruning is a real but bounded chore for reference in cycles 3–5, and pruning plus building fit inside the Day [H3.3] |
| I10 | Careful and reference never brown out for more than 5% of a Day [H2.6] |
| I11 | The sandbox runs 10 cycles without softlock or termination, with capped quotas and output every cycle [H2.7] |
| I12 | No economic softlock: from an empty Stock you can rebuild a drill, smelter, kiln and assembler within one Day |
| I13 | Night 1 is gentle (scripted events, no losses), and every profile meets the Visitor or its glimpse by Night 4 [H1.2, M1.3] |
| I14 | The Gland tap is a real bargain: a tapped reference player still meets quotas but runs at least 10 Attention hotter by Dusk 4 [M2.9] |
| I15 | Night delivery is clearly the better strategy: the reference player ends every cycle at least 0.5 quota-units of slack above a Day-only deliverer (v5) |
| I16 | A Day-only deliverer who keeps production running still meets every quota, but never comfortably (margin at most 0.35) (v5) |
| I17 | The night can't be skipped entirely: Day-only delivery with production idled at night misses a quota, without terminating inside the MVP (v5) |
| S1 | Data schema, enums and cross-references (including the UI layout rules and the Hatch window) [H5.1, H5.2] |

**Profiles** (`data/sim_profiles.json`, each with a `note`): careful (lights everything, stops production at Stirring+ nights), reference (`map.json` `referenceBuild`, lamp coverage [[sim_profiles.profiles.reference.lampCoverage]]), greedy (two extra ferrite banks and a kiln, half lit), hide_inside, sated_farmer (unlit dead-end belt), tapped (taps on Day 3), sandbox (10 cycles), and two v5 probes that deliver only in the Day: day_ref (the reference build, production running) and day_idle (the turtle: careful build, production idled at night). Everyone else delivers at Dusk and Night. Defenders repair with [[sim_profiles.sim.defender]].

**Robustness sweep:** `MS_SEEDS=1,2,3,4,5,6,8,9,10,12,13,14 python3 model/run_all.py` (12 extra seeds) passes all 18 invariant and schema checks. The sweep checks Appendix A against the canonical three-seed output.

### 6.4 Dominant-strategy watchlist
| Strategy | Why it fails | Guard |
|---|---|---|
| Hide Inside every night | Unattended Severs, cascades, the Visitor at the Hab edge, rising A, and an unguarded quota line | I5 |
| Light everything | Works, but it costs burners and tallow, and the fixed spots cap it. Careful does this and earns a thin margin | I1, I3 |
| Sacrificial dead-end belt to farm Sated | Sated counts only losses on routes that end in a consumer; Feeders and Knocking ignore dead ends | I6 |
| Burner Rings everywhere | Hand-fed ([[buildings.buildings#burner_ring.buffer]] buffer); repel only the Visitor | data |
| Deliver only by day, never touch the night premium | Meets quota only thinly (I16), ends every cycle well behind a night deliverer (I15), and the turtle version misses a quota (I17) | I15, I16, I17 |
| Bank quota items | The Hatch accepts current-quota items only until the quota is met, then blocks; no carry-over | [[buildings.buildings#remittance_hatch.accepts]] |

---
## 7. Content (MVP)

| Kind | MVP content | Data |
|---|---|---|
| Resources | Ferrite ore, calcite, tallow | `map.json` `spots` |
| Recipes | Plate, lime, gear, wire, Component 7, flare (after Flare kit) | `buildings.json` `recipes` |
| Logistics | Belt, splitter, underpass | `buildings.json` |
| Production | Drill (any spot; the spot sets the resource), smelter, kiln, assembler | `buildings.json` |
| Power and light | Tallow burner, power mast, lamp, Burner Ring; Floodlight and Light Priority Relay via tech | `buildings.json`, `tech.json` |
| Core | Hab (Ports, tallow inlet, fabricator), Remittance Hatch A and B | `buildings.json`, `map.json` `anchors` |
| Tools | Cutter (prune), Torch (burn), Flare | §8.10 |

**Rules an implementer would otherwise invent** (fields in `buildings.json`):
- **Construction** is one sequential queue, paid from Stock when a job starts, within [[buildings.rules.constructionRange]] tiles. The reference player builds in plan order, and a later job may jump ahead only if it uses nothing the head of the queue is short of.
- **Tallow loop:** tallow drills belt into the Hab tallow inlet ([[map.anchors.hab.tallowInlet]]). Burners draw from Stock ([[buildings.buildings#tallow_burner.fuelSource]]) and throttle with load. At the cap, tallow drills Block (not Working: no noise, no extraction).
- **Unpowered drills** run at [[buildings.buildings#drill.unpowered.speedMult]] speed, make noise in proportion, and count as Worked.
- **The Hatch** accepts current-quota credit until the quota is met, then blocks. It is open during [[quotas.hatch.openPhases]] and closed in Dawn while it resolves. Items delivered during [[quotas.hatch.nightPayPhases]] count [[quotas.hatch.nightPayMult]] times toward the quota.
- **The fabricator:** while any Stock item is below its floor ([[buildings.buildings#hab.fabricator.floors]]), the Hab slowly makes it from nothing. That's the anti-softlock (I12). **Nothing needed to make lime costs lime** ([[buildings.rules.noLimeForLime]]).
- **The door tile isn't buildable** ([[map.anchors.hab.doorBuildable]]).
- **Light recompute triggers:** [[buildings.rules.lightRecomputeTriggers]], with a full relight in ≤ 2 ms (§12.5).

**Starting state:** `map.json` `prebuilt` (burners, masts, lamps, Hatch A, and a tallow drill with an **unlit** belt to the Hab). Starting Stock is derived by the harness (Appendix A). The unlit tallow belt is deliberate: it's the first thing Feeders find, and the reference player lights it on Day 2.

---
## 8. Systems

### 8.1 Cycle and ambient light
Phases and lengths: [[events.cycle.phases]]. Day is Dim on open ground and Dark in the Ribs, Weeping and Deep rim ([[map.zones]] `ambientDay`). Dusk and Dawn ramp ambient smoothly through a shader uniform. The siren sounds at the start of Dusk, and the Hatch's night rate starts at the same moment (it has been open since the Day began). At Restless and above, the Hold also runs by day in the Dark zones, at [[events.dayHold.rateMult]] rate (M1.4).

### 8.2 Power and tallow
`supply = burner PU × burners with fuel`. `demand = Working consumers + lamps On + Hab`. If demand > supply there's a **Brownout**: every consumer runs at `supply/demand`, including lamp radius, so a brownout makes the dark bigger. Burners throttle with load; the Relay (tech) serves lamps first.

### 8.3 Light, vision, Memory, telemetry
- **Light grid:** `light = max(ambient, sources)`. Rock and Mass block it. Recompute on [[buildings.rules.lightRecomputeTriggers]].
- **Visible** = line of sight ∧ (distance ≤ perception for that tile's light ∨ inside the cone). Perception: [[ui.vision.perceptionTiles]]. Cone: [[ui.vision.cone]].
- **Memory:** every tile ever seen keeps its static state, drawn faded ([[ui.vision.memory]]). **Telemetry:** powered buildings on the Hab's mast network show their true status unseen, including `Held`. Items, growth and events are never telemetered.

### 8.4 Attention (hidden)
- **Gain per minute** = `kExtraction × items extracted + kNoise × noise` ([[events.attention.kExtraction]], [[events.attention.kNoise]]), times [[events.attention.nightGainMult]] during [[events.attention.nightGainPhases]].
- **Decay** by Day only ([[events.attention.decay]]), faster on a Fallow day.
- **Floor:** applied once at each Dusk ([[events.attention.floorAtDusk]]), rising per night in the sandbox up to a cap ([[events.attention.sandboxFloor]]). **Baseline** = [[events.attention.baselinePerOrgan]] per tapped organ.
- **Instant changes:** [[events.attention.instant]]. **Per second:** [[events.attention.perSec]] (hiding Inside, Visitor gaze).
- **Signs:** heartbeat, vein pulse speed, and intrusion lines per Tier (`text.json` `intrusion`; Dormant lines appear only through the night Teletype event, L1.5).

### 8.5 Night Director
- **Budget:** `TP = tpBase + floor(A/10) × tpPerTenAttention + N × tpPerNight` at the Dusk A ([[events.director.tpBase]]). The peak's cost is reserved first. Calm and Dread multiply the rest ([[events.director.budgetMult]]). A Sated night scales the next night's minors (§8.8).
- **Timeline:** quiet until [[events.director.quietUntilSec]] s. BuildUp minors spend at most [[events.director.buildUpShare]] of the budget, at Tier spacing ([[events.director.minorSpacingByTier]]). The peak lands at [[events.director.peakAtSec]] s. The **Aftermath** spends the rest ([[events.director.aftermath]]): the planet exploits whatever the peak broke (M3.6).
- **Peak choice:** a weighted pick per Tier with no repeat from the night before ([[events.director.peakWeightsByTier]]), so "Restless = Knocking" is likely, not certain (H1.2). Gland-tapped players can draw the Visitor from Restless.
- **Night 1** is scripted ([[events.director.night1]]): a Flicker peak, gentle minors, and a set piece. At [[events.director.night1.setPiece.atSec]] s, if you're Inside or in the Hab's light, three slow knocks on the Hab wall. No damage. Captioned.
- **Guaranteed glimpse:** if no Visitor has appeared by Night [[events.director.glimpseIfNoVisitorByNight]], everyone gets a glimpse of it at the tip of the cone (M1.3).
- **Unattended** ([[events.director.unattended]]): from Night 2, once you've been Inside past the grace period, Flicker Severs instead of flickering, and the teletype says `OPERATOR, YOUR LAMPS ARE UNATTENDED.`
- At most one loud event per night, always preceded by the silence duck. All events leave at Dawn.

### 8.6 Events
Five MVP events plus the glimpse and the Night 1 set piece. Full parameters are in `events.json` `events`. Fields are enums or numbers, validated by S1 (H5.2).

| Event | Class | Telegraph | Targets ([[schema.enums.targetRule]]) | Act | Counter |
|---|---|---|---|---|---|
| Teletype | minor | clatter | — | an intrusion line | — |
| Flicker | minor | lamp buzz | `edge_lamp_max_darkness` | flickers; at Restless+ or in Brownout the lamp goes Off for a while; Unattended: Severs | power surplus |
| Feeders | minor | wet clicking | `dark_cargo_run`: unlit tiles × flow; ignores dead ends | eats items at a Tier-scaled rate ([[events.events#feeders.act.itemsPerSecByTier]]) until the run is lit | light the belt, repair lamps |
| Knocking | peak, loud | three knocks, [[events.events#knocking.telegraph.sec]] s | `outermost_lamp_max_work`: the quota line ×[[events.events#knocking.target.quotaWeight]], Dark zones ×[[events.events#knocking.target.darkZoneWeight]]; ignores dead ends; with no lamp: knocks on the Hab | Severs the outermost lamp, which starts a cascade | repair before the cascade ticks; redundant lamps |
| Visitor | peak, loud | a long, close exhale | `player` | see below | stand Lit, flare, repair, Burner Ring |
| Glimpse | glimpse | none | `cone_tip` | [[events.events#glimpse.act.frames]] frames | — |
| Hab knock | set piece | three knocks | `hab` | none | — |

**The Visitor has teeth (H1.1).**
- It spawns on a Dark tile within the spawn arc, at cone radius + 1, clamped to [[ui.camera.onScreenClampOfHalfExtent]] of the visible half-extent **along the spawn direction**, and outside HUD rects (M4.3).
- **Unwatched**, it routes along walkable tiles toward the nearest non-severed lamp within [[events.events#visitor.act.snuffRadius]] tiles, at [[events.events#visitor.act.stepTiles]] tiles per [[events.events#visitor.act.stepEverySecUnwatched]] s. It walks to the light’s edge: the walkable dim/dark tile closest to that lamp, accounting for all active lights. It only targets lamps with an edge reachable through dim/dark ground. It snuffs only once within [[events.events#visitor.act.snuffEdgeToleranceTiles]] tiles of that edge tile’s centre, then resumes creeping toward the player for [[events.events#visitor.act.snuffEverySecUnwatched]] s before seeking another lamp. Without a reachable lamp in range it creeps toward the player. The light edge comes to you.
- **Watched**, it freezes, but costs Attention ([[events.attention.perSec.visitorGaze]] per second, capped per encounter).
- **Reach** happens when it's adjacent and you stand on Dim or Dark ([[events.events#visitor.act.reachWhenPlayerOn]]). Reach means Down. Standing on Lit is the only safe ground.
- Lit ground under it or a nearby flare banishes it. Going Inside doesn't make it leave: it moves to the Hab's light edge and snuffs the lamps doing the most work ([[events.events#visitor.act.insideBehaviour]]). It leaves at its timeout or at Dawn, comes once a night at most and never two nights running, and a fuelled Burner Ring repels it.

The route-level balance harness approximates Visitor travel and the post-snuff pause with the snuff interval; the Dark slice resolves movement and edge arrival on fixed ticks.

### 8.7 What the dark does
| Mechanic | Rule | Tier scaling |
|---|---|---|
| Graze | Every unlit tile of a moving cargo belt loses items at night, capped by the belt's flow | [[events.graze.perDarkTilePerSecByTier]] |
| Night Hold | A cluster produces in proportion to its working lamps over the lamps a fully lit cluster needs. The rest is `Held`, telemetered and listed in the Ledger | from [[events.nightHold.minTier]] |
| Cascade | Each route with an unrepaired Severed lamp loses its next lamp outward every [[events.lampCascade.everySec]] s; that lamp flickers for [[events.lampCascade.flickerSec]] s before severing | — |
| Repair | [[buildings.buildings#lamp.repair]] per lamp; you have to be there | — |

Appendix A shows the result in its `loss%` and `held` columns.

### 8.8 Sated (H2.2)
At Dawn, if losses on routes ending in [[events.sated.countsRoutesEnding]] reach [[events.sated.lossFractionOfNightOutput]] of that night's output, the planet is Sated: A changes by [[events.sated.attention]], the next night's minors scale by [[events.sated.nextNightMinorMult]], and it can't happen again for [[events.sated.cooldownNights]] nights. No tallow grant: Sated is a real sacrifice, not a farm (I6).

### 8.9 Growth and pruning
- **Spread:** `p = p0 × light × (1 + A/100) × night` per neighbour per second ([[events.growth.p0]], [[events.growth.lightMult]], [[events.growth.nightMult]]).
- **Stages:** Fuzz → Vein → Mass at [[events.growth.stageSec]]. Prune cost per tile by stage: [[events.growth.pruneSec]].
- **Seeds:** one per [[events.growth.woundSeedEveryItems]] items extracted (wound seeds near drills), Dawn seeds at one per [[events.growth.dawnSeedsPerAttention]] A, and one per Feeders or Knocking event.
- **Burn** clears [[events.growth.burnArea]] for [[events.growth.burnTallow]] tallow and adds Attention per tile.
- The harness turns this into prune-seconds per seed (Appendix A) and checks the Day share (I9).

### 8.10 Player, Hold, Down
- Health: Fine → Hurt → Bleeding → Down, shown through vignette, limp and heartbeat. No bar.
- **The Hold:** at night, on a Dark tile, not Inside: [[events.hold]]. By day in Dark zones at Restless+: [[events.dayHold]].
- **Down:** [[events.down]]. You wake Inside, the night continues, and you lose Attention and Stock as listed.
- **Tools:** Cutter (auto-targets the nearest growth within [[ui.input.pruneAutoTargetTiles]] tiles), Torch (burn along the aim), Flare (after the Flare kit).

### 8.11 Quotas, Hatch, termination, endings
```mermaid
stateDiagram-v2
  [*] --> Posted: Day N start (Hatch open at the base rate)
  Posted --> NightRate: Dusk N (Hatch pays the night premium)
  NightRate --> Resolve: Dawn N start (Hatch closes)
  Resolve --> Met: credit >= quota (Scrip; misses = 0)
  Resolve --> Missed: else (Attention + missedQuota; misses += 1)
  Missed --> Terminated: misses == 2 and N <= 5
  Missed --> Silent: sandbox (N > 5)
  Terminated --> [*]: restore the previous Dawn
  Met --> Posted: N+1
  Missed --> Posted: N+1
```
- Quotas: [[quotas.quotas]]. Hatch B from cycle 3 ([[quotas.quotas#3.hatch]]); Hatch A sinks at Dawn 2. v5 keeps the move to the Deep rim: it makes the quota line a long line through a Dark zone, which is what makes the night premium a real risk and a day delivery a real lamp bill.
- **Credit:** each delivered item adds 1 credit by day and [[quotas.hatch.nightPayMult]] at Dusk and Night. The quota is in credit. The Scrip pays on the quota, not per item. Items the dark eats off the quota line lose their credit, so night delivery is exposed to Feeders, Knocking and Graze, and day delivery is not. A player may split a quota across both windows.
- **Throughput:** the Hatch accepts [[quotas.hatch.itemsPerSec]] items/s. Its reference supply line is limited by one Hab Port ([[buildings.buildings#hab.portRate]]) and one belt ([[buildings.buildings#belt.speedTilesPerSec]] × [[buildings.buildings#belt.itemsPerTile]]). A night deliverer needs fewer items for the same quota, so the line is busy for about as long as in v4 and stays a target (I7). A Day-only deliverer must also leave Stock for the build queue (it builds first), which is why its margin is thin.
- The Quota card shows credit so far and, from Dusk, that it is counting at the night rate ([[text.system.hatchPremium]]).
- **Dawn 5 resolution order** ([[quotas.dawn6Order]]): resolve Quota 5 first, then pick the ending from Quota 5 and the tap. The termination rule never fires at Dawn 5; a missed Quota 5 gives the Terminated ending (M3.5).
- **Endings:** tapped / untapped / terminated ([[text.endings]]).
- **Sandbox:** quotas grow per cycle from Quota 5 and are capped ([[quotas.sandbox]]). A miss makes the Concern go silent; there's never a restore loop (H2.7, I11).

### 8.12 The Gland tap
At the Gland in the Weeping, hold Context for [[buildings.rules.glandTap.holdSec]] s. Effect ([[buildings.rules.glandTap]]): production speed up, power and noise unchanged, Attention up immediately, Baseline raised, Visitor eligible from Restless. Ichor, the Cannula and Tissue are cut (`later.md`). I14 shows the bargain: more margin, a hotter planet.

---
## 9. Progression and tech
Bought Inside the Hab with Scrip ([[tech.nodes]]):
- **Relay**: lamps are served first in a Brownout.
- **Flare kit**: unlocks the flare recipe, the portable counter.
- **Floodlight** (requires Relay): a [[buildings.buildings#floodlight.beamDeg]]° beam aimed when placed. It lights long quota lines cheaply.

All three are about the night (M3.4). Per-cycle pacing (Tier, peak, losses, margins, tallow drills, burners) is printed by the harness for every profile in Appendix A, not hand-written here (L5.5).

---
## 10. Narrative, world, art and audio
- **Premise:** the station extracted "industrial feedstock" for the Concern, and the crew went silent. The Concern speaks only through the teletype: upbeat, procedural, a little too interested. Never stated outright: the planet is a body, and the Hatch feeds something the Concern serves, or is. Text lives in `text.json`; I draft it, and Phill approves it before M4.
- **Tone:** dread over jump scares; at most one loud stimulus per night, always after silence; never a creature in full; body horror through texture and sound, never gore; humour only in the Concern's voice.
- **World:** [[map.size]] tiles, authored in `map.json` (overview: `data/map-ascii.txt`). Dim by day: Station Core (Hab, Hatch A), Fat Fields W (tallow), Shallows S (ferrite). Dark by day: Ribs N (calcite), the Weeping E (the Gland), Deep rim NE (Hatch B).
- **Art:** Factorio-style 3/4 (decided Dec 7 2026, §15.2 #7): a square [[ui.camera.tilePt]] pt grid under a top-down camera, with sprites drawn slightly from the front so tall objects overhang upward and are y-sorted. It is not isometric. Pixel art with nearest-neighbour filtering; terrain like skin and cartilage, sodium-amber lamps against maroon-black dark.
- **Audio** (positional, every sound captioned with a direction): hum = Working; the hum stops = Idle, Starved or **Held**; wet clicking = Feeders; three knocks = Knocking; a long close exhale = the Visitor; a low hiss underfoot on a dark belt = Graze; heartbeat = Tier. False ambient sounds never mimic a telegraph.
- **Haptics:** placement tick, sharp single for a Severed lamp in view, rising buzz for the Hold telegraph.

---
## 11. Controls, camera and UI (landscape)
All values are in `data/ui.json`. S1 checks the layout rules: rects stay inside the frame, build-mode rects never overlap, and the stick is off while a tool is selected.

### 11.1 Camera and layers
- **Projection:** a plain top-down camera over a square grid ([[ui.camera.projection]]). Sprites are drawn from slightly in front, so a tall object (drill, burner, mast, Mass, rock) overhangs the tile above it and sprites are y-sorted ([[ui.camera.spritesYSorted]]). Placement, belts, light and line of sight all stay on the square grid, so nothing in the sim or the data changes.
- The camera follows the player with a look-ahead along the aim ([[ui.camera.lookAheadOfConeRadius]] of the cone radius). Walk zoom is [[ui.camera.walkZoom]] and eases over Dusk.
- Anything the horror depends on (Visitor spawn, Knocking highlight, glimpse) stays within [[ui.camera.onScreenClampOfHalfExtent]] of the half-extent and outside HUD rects. If it can't, an edge caption arrow shows instead.

### 11.2 Walk mode
- A drag in the stick zone ([[ui.walkModeHud.stickZone]]) spawns a floating stick; a drag on the right aims the cone ([[ui.input.aimHoldSec]] s hold). Both work at once.
- Context, Tool, Sprint and Build sit in a bottom-right 2 x 2 grid ([[ui.input.buttonGrid]]: 56 pt hit rects on a 68 pt pitch, so knobs never touch). Context does the nearest action ([[ui.input.contextRangeTiles]] tiles): Repair, Read, Salvage, Feed, Idle, Toggle lamp, Enter. The Map button ([[ui.walkModeHud.mapButton]]) sits under the power card.

### 11.3 Build mode: walking and drawing are separate (H4.2)
```
750 x 369 pt (iPhone 12, after safe areas)
+------------------+------------------------------------+------------------+
| Quota card       |                                    | Power + Stock    |
+------------------+                                    +------------------+
|[Loupe L]                                              [Loupe R]  |  [ ✓ ] |
|                                                                  |  [ ↻ ] |
|              drawing area: 1 finger draws/places                 |  [ ✗ ] |
|              2 fingers pan and pinch                             |        |
+----------+                                                       +--------+
| WALK pad |   [ Build bar: Logistics | Extraction | Production |  | Exit   |
| (hold)   |     Power | Light | Growth tools ]                    |        |
+----------+-------------------------------------------------------+--------+
```
- Rects: [[ui.buildModeHud]]. Rules: [[ui.buildModeRules]].
- **While a tool is selected, the stick is off.** One finger always draws or places; it never pans. Two fingers pan and pinch. To walk, hold the **Walk pad** and drag on it like a stick; the camera follows.
- **Edge auto-pan** ([[ui.input.edgeAutoPan]]) runs only in the frame-edge bands outside HUD rects, so it never fires from the Walk pad, build bar or confirm column.
- **The loupe** appears in the upper corner opposite the finger, *below* the HUD cards (Loupe L / Loupe R rects). The ghost renders [[ui.input.loupe.ghostOffsetTiles]] tiles above the finger.
- **Placement:** pick, tap, then ✓ / ↻ / ✗ ([[ui.buildModeHud.confirmOrder]]); belts are a dragged L-route. Hammer refunds in full; undo per [[ui.input.undo]]. **Planned ghosts** on unseen tiles build themselves when seen, in range and affordable (cap [[ui.input.plannedCap]]).
- Build mode exits on damage, isn't available Inside, and doesn't pause events.

### 11.4 Map screen (H4.1)
Open it from the Map button or the Hab teletype ([[ui.mapScreen]]). It draws Memory for the whole map, telemetry glyphs (Working, Idle, Starved, **Held**, Unpowered), Night Ledger pins, Planned ghosts and an optional noise overlay. It doesn't pause the game, and it closes when you take damage. Pins mark *where* to look, never the new state.

### 11.5 HUD and Ledger
- Top-left: day dial and Quota card (credit so far, and the night rate once Dusk starts). Top-right: power gauge and top Stock items, tallow always shown. No health or Attention bars.
- **Night Ledger at Dawn:** items grazed and eaten, machine-seconds Held, lamps Severed, Down losses, quota result, Scrip.

### 11.6 Accessibility
[[ui.accessibility]]: captions with direction arrows, haptic toggles, reduce flashing, extra night visibility on remembered tiles, and night intensity (Calm, Standard, Dread). Calm halves the minor budget and stops the Visitor from Downing you. The game is landscape and two-handed; one-handed play is out of the MVP (`later.md`; decision in §15.2).

---
## 12. Technical architecture

### 12.1 Project layout
```
project.yml (XcodeGen)   App/ (SwiftUI shell, HUD, Map screen, SKView host)   Game/ (Scene, Camera, Input → Commands)
Render/ (TileLayers, Entities, VisionShader)   Audio/   Haptics/   Persistence/   Resources/Content/*.json (= gdd/data)
MarrowSim/ Swift Package (iOS + macOS + Linux, no Apple-only frameworks): World, TileGrid, Memory, Belts, Power, Light, Visibility, Noise,
  Growth, Attention (internal), Director, Events, Quota, Player, Commands, RNG, Content. Public: PlanetSigns only.
```

### 12.2 Simulation
- A fixed 20 Hz tick with at most 4 catch-up ticks per frame. Commands apply at tick start, so the sim is deterministic given seed + command log.
- Belts and machines run every tick; power at 2 Hz or on change; light on [[buildings.rules.lightRecomputeTriggers]]; visibility at [[ui.vision.losHz]] Hz; growth, noise, Attention and Graze at 1 Hz; the Director at 2 Hz.
- **`model/sim.py` is the reference implementation** of the economy, Attention, Director, events and quotas. `MarrowSimTests` replays its scripted checks and one reference cycle within ±2%.

### 12.3 Data model
TileGrid as flat arrays; a Memory table keyed by building id; buildings as struct-of-arrays; belt lines as integer-position item lists (v3 belt rules carry over). Content loads from JSON into Codable defs, and `ContentValidationTests` run the same checks as `schema_check.py`.

### 12.4 Rendering and the vision shader
- **Vision texture:** one `SKMutableTexture` covering the camera window plus a margin, updated at the LOS rate. R = light × line of sight; G = remembered.
- **One `SKShader`** on every layer and sprite samples the texture from `gl_FragCoord` through a screen→texel transform, with y-flip and contentScale handled in the transform.
- **Filtering:** nearest-neighbour sampling for line of sight (no light leaking through rock), plus an analytic cone edge ([[ui.vision.coneSoftEdgeTiles]] tiles soft) computed per fragment, so the cone rotates smoothly (M4.4).
- **3/4 sprites:** an overhanging sprite samples the vision texture at its base (foot) tile, not per fragment, so a tall object is lit or hidden with the tile it stands on and never leaks light over the tile above it. Line of sight is computed on the square grid; walls and Mass occlude by tile, and their drawn overhang is cosmetic.
- Fallback: the cone ignores per-tile line of sight. The M0.4 spike proves all of this on device first.

### 12.5 Budgets (A14, test thresholds)
- 60 fps; sim tick ≤ 4 ms average.
- Stress Scene: 1,500 belt tiles, 250 buildings, 3,000 items, 2,000 growth tiles.
- Light + visibility ≤ 2 ms per update; vision shader ≤ 1.5 ms GPU.
- ≤ 60 draw calls; ≤ 400 MB; save ≤ 200 ms.

### 12.6 Save, build, CI
- **Save:** Codable → JSON → LZFSE → `Application Support/saves/slot1.sav`, written atomically. It stores **the SHA-1 of `map.json`** alongside the tile deltas. On a hash mismatch, load uses the base map snapshot embedded at the last schema bump, or refuses with an export prompt (L4.8). Autosave at every Dawn (a 2-deep ring for termination) and on background. Export/Import via the share sheet.
- **CI** on a GitHub Actions macOS runner:
  - pin Xcode with `xcode-select`;
  - `xcodegen generate`;
  - `python3 gdd/model/run_all.py` (fails the build on any FAIL);
  - `swift test --package-path MarrowSim`;
  - `xcodebuild ... CODE_SIGNING_ALLOWED=NO` with `CFBundleVersion = $GITHUB_RUN_NUMBER`;
  - zip `Payload/` into `MarrowStation-<sha>.ipa`.
- **Sideload** with SideStore/AltStore. Never delete the app or switch Apple ID without exporting the save first, because the container would be wiped (L4.7).

---
## 13. MVP scope ("First Shift")
**Goal:** on Phill's phone, prove that (1) the factory is satisfying with the lights on and (2) the dark is frightening because of what the factory does.

**In:** the map; belts, splitter, underpass; drill, smelter, kiln, assembler; burner, mast, lamp, Burner Ring; Relay, Flare kit, Floodlight; Hab with Ports, tallow inlet and fabricator; Hatch A/B; growth with Prune and Burn; Memory, telemetry, Planned ghosts, Map screen; **5 events** (Teletype, Flicker, Feeders, Knocking, Visitor) plus the glimpse and the Night 1 set piece; Graze, Hold, cascade, Unattended, Sated; the Gland tap; 5 quotas, termination, 3 endings, capped sandbox; audio, captions, haptics; 1 save slot plus export; a debug menu (force Tier or event, Stress Scene, FPS overlay, give items).

**Cut to `later.md` in v4:**
- Events: Tremor, Burrower, the Feeders "Teeth" variant.
- The Tallyman and all Drifters.
- Organ economy: Tissue, the Graft catalog, the Quiet and Fast drills, the Cannula and Ichor (the tap is now a flat speed multiplier).
- Defences and storage: Battery, Anchor, Lime Wall, Salt, Storage Crate.
- Bloom.
- Controls: tap-to-walk, left-handed mirroring, the one-hand preset.
- Extra save slots.

---
## 14. Milestones and acceptance criteria
Each milestone ends with an IPA. [A] = automated, [P] = Phill on device.

**M0 Skeleton and fear spike**
- M0.1 [A] CI builds the IPA on every push, and `run_all.py` and `swift test` pass.
- M0.2 [P] Sideload installs; menu in < 5 s; stick and aim work at the same time. M0.3 [P] A save survives one re-sign.
- **M0.4 [P] Vision-shader spike:** a mutable texture sampled through `gl_FragCoord` over 4 tile layers plus 1,000 y-sorted sprites (including tall, overhanging ones), on the iPhone 12 at 60 fps with the shader ≤ 1.5 ms GPU. The cone edge stays smooth while rotating, and no light leaks through a rock wall. If it fails, switch to the fallback before M1.
- **M0.5 [P] Dark slice:** a placeholder map with the cone, the Hold, a lamp line with cascade, a Visitor (snuffing lamps when unwatched, Reach on Dim/Dark), and audio with captions. Each night a relay breaks on a reachable Dark tile at least [[events.darkSlice.relay.minDistanceFromLightTiles]] walkable tile steps from the fully working lamp line's Lit/Dim footprint. Deterministic placement varies by night. Hold REPAIR within [[events.darkSlice.relay.repairRangeTiles]] tile for [[events.darkSlice.relay.repairSec]] s continuously; release, leaving range, or changing repair target resets progress. Lamp and relay repairs cannot progress together. The relay emits no light. An unfixed relay at Dawn costs [[events.darkSlice.relay.failDowns]] Down without knockout or teleport, before checking survival; three Downs lose. HUD status and an off-screen arrow track the errand; the beacon blinks red (each blink half-cycle [[events.darkSlice.relay.blinkSec]] s), then stays green, with directional break captions and a repair chime. Phill plays 3 nights. Verdict: is it tense (y/n), and does looking away feel dangerous (y/n)? Any "n" means revising §8.6 before M1.

**M1 Lights-on factory**
- M1.1 [A] Ratio, belt, faces and splitter tests pass; content validation passes.
- M1.2 [P] From the start state, Phill builds a drill → smelter line into a Hab Port, then to the Hatch, by touch in ≤ 5 min, using only the teletype.
- M1.3 [P] With a tool selected, one finger never pans and the stick is off. The Walk pad walks. A 20-tile L-belt places with one drag and ✓, with the loupe below the HUD on the opposite side. Undo works.
- M1.4 [P] The info panel shows Working, Idle, Starved, Blocked and Held.

**M2 The dark**
- M2.1 [A] Power, throttle, tallow-inlet and cap-Block tests pass. One cycle = the sum of [[events.cycle.phases]] ±1 s.
- M2.2 [P] The night cone tip stays on-screen in all 8 aim directions. Remembered tiles look faded; unseen tiles are black.
- M2.3 [P] The cone lags thumb rotation by ≤ 1 frame at 60 fps (debug overlay).
- M2.4 [A] Hold timings match [[events.hold]].
- M2.5 [P] The Map screen shows telemetry for a wired smelter off-screen, plus Ledger pins.
- M2.6 [P] A Planned belt across unseen tiles builds itself as Phill walks along it.

**M3 It's alive**
- M3.1 [A] Attention, Director, Graze, Hold, cascade, Sated and growth tests replay the harness's expectations: I6, I7 and I13 scripted, and one reference cycle within ±2%. Only `PlanetSigns` is visible to the app target.
- M3.2 [A] The Visitor state machine: unwatched, it physically approaches a lamp and Severs only on arrival at its light’s edge, then resumes creeping toward the player; watched, it moves and Severs none; it doesn't leave when you go Inside.
- M3.3 [P] Each event forced from debug matches §8.6, and the silence duck comes only before loud events.
- M3.4 [P] The Night 1 knock happens; the glimpse appears by Night 4 on a careful save.
- M3.5 [P] **Night gate:** Phill plays Nights 3–5 from debug saves at each Tier. Is at least one night tense, and is Restless worse than Stirring?

**M4 First Shift = MVP**
- M4.1 [A] Quota, Hatch window, night-premium credit (a Day delivery counts 1, a Dusk or Night delivery counts the multiplier, a lost quota item loses its credit), termination, Dawn-5 order and sandbox-cap tests pass.
- M4.2 [P] The correct ending for tapped, untapped and terminated saves. M4.3 [A] Save round-trip gives the same hash; a map-hash mismatch takes the migration path.
- M4.4 [P] Stress Scene within §12.5 budgets. M4.5 [P] Every §11.6 setting visibly works.
- M4.6 [P] Two playthroughs reach Dawn 5 in 45–60 min: one idling every night from Night 2, one greedy. The greedy run is a Tier higher by Night 4 (debug log). A night spent entirely Inside costs ≥ 15% of that cycle's quota margin.

**M5 Polish:** art, audio, tuning. M5.1 [P] Verdict: is the factory satisfying (y/n), and is a night genuinely tense (y/n)?

---
## 15. Risks and open questions

### 15.1 Risks
| Risk | Mitigation |
|---|---|
| The sim's profiles aren't real players | M0.5, M3.5 and M4.6 put Phill's hands on it |
| I8 is marginal for the hider on some seeds (sweep §6.3) | Watch it at M3.5; the levers are Graze rates or the Unattended delay |
| The Day-only deliverer is the sim's guess at how a real player would avoid the night, and its margin is clipped at the build reserve | Phill plays it at M4.6; the levers are [[quotas.hatch.nightPayMult]] and the quota sizes (quotas can't grow past what I16 allows) |
| A larger premium or a faster Hatch would let night players finish in Dusk, before the Director acts, and weaken I7 | [[quotas.hatch.itemsPerSec]] is set so big quotas run well into the night; I7 checks it |
| Night deliverers now run very comfortable margins (their bands are the v4 bands times the premium), so a miss is mostly a hider or turtle problem | Watch at M4.6; raise quotas only if I16 stays green |
| Graze is invisible and could read as random | The Ledger, the Graze hiss on the belt, and telemetry make it legible after the fact |
| Night Hold might feel unfair | `Held` is shown in telemetry and the Map; the fix is always "add light" |
| The vision shader on Metal | M0.4 before M1, with the fallback |

### 15.2 Decisions (Phill, Dec 7 2026)
Phill's answers to the six open questions in v4, plus two more settled the same day.

| # | Question | Decision (Dec 7 2026) | Where it lands |
|---|---|---|---|
| 1 | When does the Hatch take quota? | **Changed from the v4 default.** All day, but Dusk and Night deliveries pay more (×[[quotas.hatch.nightPayMult]]). The Hatch still moves to the Deep rim after Night 2. | §1.3, §3, §5.1, §8.11, I15 to I17 |
| 2 | How is hiding Inside punished? | Unattended and rising Attention (default kept). | §5.1, I5 |
| 3 | How soon does everyone meet the Visitor? | A glimpse for everyone by Night 4 (default kept). | §8.5, I13 |
| 4 | What happens on two missed quotas? | Termination, which restores the previous Dawn (default kept). | §8.11 |
| 5 | One-handed play? | Cut from the MVP. The game is landscape and two-handed (default kept; landscape confirmed). | §4, §11.6, `later.md` |
| 6 | Who writes the in-game text? | I draft all of it and Phill approves it before M4 (default kept). | §10, `text.json` |
| 7 | Camera and art style? | Factorio-style 3/4: a square 32 pt grid, top-down camera, sprites drawn slightly from the front with tall objects overhanging upward and y-sorted. Not isometric. Pixel art. | §10, §11.1, §12.4, M0.4 |

**Why the Hatch change is shaped this way.** v4 forced night work by locking the Hatch to Dusk through Night. With it open all day, the forcing has to come from pay. The premium is [[quotas.hatch.nightPayMult]]: a night deliverer needs a third fewer items, and a Day-only deliverer, who also has to finish building before it delivers, still meets every quota but only thinly. Quota 4 fits the reference Port and belt during the premium window, including losses, while preserving the thin Day-only margin (I16). The Hatch's throughput was lowered so night deliveries last about as long as they did in v4 and the quota line is still a target. Only I1's bands changed (§16).

---
## 16. Changelog
- v1–v3: see earlier docs.
- v5 (Dec 7 2026): Phill's §15.2 answers recorded as decisions (§15.2). **Design change:** the Remittance Hatch is open all Day, Dusk and Night (Dawn closed), and Dusk and Night deliveries count ×[[quotas.hatch.nightPayMult]] toward the quota; Hatch throughput set to [[quotas.hatch.itemsPerSec]] items/s (v4: 8, night-only). The Hatch still moves to the Deep rim after Night 2. Quota sizes are unchanged. Harness: two Day-only probe profiles (`day_ref`, `day_idle`), three new invariants (I15 to I17), and I1's margin bands are now the v4 bands times the premium (an invariant change: night deliverers now run larger slack by design). Day-only delivery builds before it delivers and stocks tomorrow's quota overnight. Also: camera and art settled as Factorio-style 3/4 (§10, §11.1, §12.4); landscape and two-handed confirmed; text approval gate restated; teletype line `text.system.hatchPremium` added. v4 files are kept in `archive/v4/`.
- v4 (Dec 6 2026): structural rewrite. The harness and invariants are the contract, and the data is the single source of truth. MVP trimmed. Night forcing functions added. The Visitor got teeth. The tallow loop is closed. Sated became a percentage rule. The sandbox is capped. Map screen, build wireframe, M0.4 and M0.5 added.

---
## Appendix A: Harness output
`python3 model/run_all.py` writes this to `data/sim-output.txt`. It is pasted here unedited, and D2 fails if they ever differ.

<!-- APPENDIX-A-BEGIN -->
```text
MARROW STATION v5 HARNESS   data sha1 0795d7961110   seeds [7, 11, 23]
All numbers below are produced by model/sim.py from data/*.json. Tuning values are hypotheses; the invariants are the contract.

PROFILE NIGHTS (seed 7)  A=Attention at Dusk, loss=items the dark took / output from Day start to Dawn, held=machine-seconds-equivalent the dark held, m=quota margin
profile       N tier                        A peak      loss%  held  met      m  work brown tallowDr burners
careful       1 dormant                     0 flicker     0.0     0  yes  +1.25  0.01     0        2       5
careful       2 dormant     4.973009920634956 feeders     0.0     0  yes  +1.16  0.02     0        3       8
careful       3 dormant     18.05328174603162 flicker     0.0     0  yes  +1.33  0.05     0        4      13
careful       4 stirring    43.72503968253998 feeders     0.0     0  yes  +0.96  0.07     0        6      18
careful       5 restless    62.98804365079367 knocking    0.1   852  yes  +0.55  0.13     0        7      20
reference     1 dormant                     0 flicker     0.0     0  yes  +1.30  0.01     0        2       5
reference     2 dormant     4.805937500000027 feeders     0.7     0  yes  +1.17  0.04     0        3       8
reference     3 dormant     17.69747331227052 flicker     0.8     0  yes  +1.34  0.09     0        4      12
reference     4 stirring   43.094219883071894 feeders     1.7     0  yes  +1.74  0.17     0        6      17
reference     5 restless    74.90579535778592 knocking    3.7   853  yes  +1.44  0.34     0        7      19
greedy        1 dormant                     0 flicker     0.0     0  yes  +1.41  0.01     0        2       4
greedy        2 dormant     5.722992063492053 feeders     0.7     0  yes  +1.52  0.05     0        4      11
greedy        3 stirring    29.45440674603164 knocking    5.2  1808  yes  +1.57  0.14     0        6      18
greedy        4 restless    66.57268844667983 feeders     8.1  2762  yes  +1.71  0.24     0        7      21
greedy        5 roused                  100.0 visitor     9.6  1825  yes  +1.12  0.28   115        8      23
hide_inside   1 dormant                     0 flicker     0.0     0  yes  +1.30  0.01     0        2       5
hide_inside   2 dormant     19.80593750000013 feeders     1.6     0  yes  +1.17  0.09     0        3       8
hide_inside   3 stirring    47.46189372672955 knocking    3.0    74  yes  +1.25  0.19     0        4      12
hide_inside   4 roused      86.20187603965465 visitor    11.8   713   NO  +1.50  0.29     0        6      17
hide_inside   5 roused                  100.0 knocking    7.2   884  yes  +0.97  0.30     0        7      19
day_ref       1 dormant                     0 flicker     0.0     0  yes  +0.00  0.01     0        2       5
day_ref       2 dormant     4.616302579365108 feeders     0.7     0  yes  +0.00  0.04     0        3       8
day_ref       3 dormant    18.044561275233615 flicker     0.8     0  yes  +0.00  0.09     0        4      12
day_ref       4 stirring    43.48362927460643 feeders     1.7     0  yes  +0.34  0.17     0        6      17
day_ref       5 roused      75.08485386352743 visitor     6.6   853  yes  +0.13  0.34     0        7      19
day_idle      1 dormant                     0 flicker     0.0     0  yes  +0.00  0.01     0        2       5
day_idle      2 dormant     4.766943452380987 feeders     0.0     0  yes  +0.00  0.02     0        3       8
day_idle      3 dormant    18.377572420634888 flicker     0.0     0  yes  +0.00  0.05     0        4      13
day_idle      4 stirring   44.086949404762294 feeders     0.0     0  yes  +0.33  0.07     0        6      18
day_idle      5 restless    63.26156051587307 knocking    0.1   852   NO  -0.07  0.15     0        7      20
sandbox       6 roused                  100.0 visitor     6.5  1010  yes  +2.21  0.37     0        7      19
sandbox       7 roused                  100.0 knocking    6.5   974  yes  +2.61  0.38   225        7      19
sandbox       8 roused                  100.0 visitor     7.2  1011  yes  +2.83  0.45   206        7      19
sandbox       9 roused                  100.0 knocking    6.6  1096  yes  +3.10  0.49   177        7      19
sandbox      10 roused                  100.0 visitor     6.6  1007  yes  +3.30  0.38   210        7      19
sated_farmer Dusk A by night [0, 5, 18, 43, 75], Sated nights none, margins [1.3, 1.17, 1.34, 1.74, 1.44]
tapped       Dusk A by night [0, 5, 34, 61, 100], Sated nights none, margins [1.3, 1.17, 2.0, 2.51, 2.66]
m for night deliverers = (quota credit delivered + free Stock at the night rate) / quota - 1; for day_ref and day_idle the Stock is read when the Day closes and counts at 1x.
HATCH (data/quotas.json): open day/dusk/night; items delivered in dusk/night count x1.5 toward the quota; 5.5 items/s.
  profiles: careful, reference, greedy, hide_inside, sated_farmer, tapped, sandbox deliver at Dusk/Night; day_ref and day_idle deliver in the Day only (day_idle also idles night production like careful).

EFFECTIVE PRODUCTION SECONDS PER CYCLE (reference, seed 7; plates made / nameplate plate rate)
  C1 508s  C2 600s  C3 600s  C4 573s  C5 565s   (cycle length 600s, Day 330s)
QUOTAS USED (data/quotas.json): Q1 290 plate; Q2 510 plate, 80 lime; Q3 390 gear, 220 lime; Q4 390 gear, 830 wire; Q5 150 c7
STARTING STOCK (derived): plate 272, gear 22, wire 72, lime 46, tallow 60
GROWTH: expected prune-seconds per seed (day seed found by patrol / night seed found next morning)
  A0: 1.2/6.0  A25: 1.2/6.2  A50: 1.3/7.3  A75: 1.3/8.2  A100: 1.4/12.1

NIGHT 3 EVENT LOG, greedy, seed 7 (t = seconds into Night)
  Dusk Attention 29.5 (stirring), Tension Points 9, peak knocking
    30s  flicker on hatch_b.0
    50s  feeders on power_c3.ta_5 (tallow, 21 dark tiles, 0.6 items/s)
   105s  knocking telegraphed; severs outermost lamp on core_fe.2 at +20s
   120s  flicker on x_ribs4.1
   140s  flicker on power_c1.ta_2
   140s  player repairs a lamp on core_fe.2
  night totals: grazed 245, feeders 14, held 1807.7s, Attention at Dawn 51.3, quota met True (margin +1.57)

INVARIANTS (each must hold on every seed)
  I1   PASS  careful, reference and greedy meet every quota inside their margin bands (slack bands x the night premium)
  I2   PASS  greed gap: greedy a Tier above careful by Dusk 4, Roused by Dusk 5; careful never Roused
  I3   PASS  tallow is the designed limit: greedy fills every tallow spot, the cap bites in C5, and greed earns no extra C5 margin
  I4   PASS  closed tallow loop: careful/reference burners never starve >10 s a cycle and Stock never exceeds the Hab tallow cap
  I5   PASS  hiding Inside is never better than defending (higher Attention, >=1.5x losses, lower margin or a miss)
  I6   PASS  no Sated farming: a dead-end feeding belt never pays (no margin or Attention gain) and Sated respects its cooldown
  I7   PASS  the quota line is a target: Feeders and Knocking prefer it, and profile runs record hits on it
  I8   PASS  nights matter: reference loses >=3% of a Restless+ cycle to the dark, a hider >=8% of a Roused cycle
  I9   PASS  pruning is a real but bounded chore for reference in C3-C5, and pruning + building fit inside the Day
  I10  PASS  careful and reference never brown out more than 5% of a Day
  I11  PASS  the sandbox runs 10 cycles without softlock or termination, with capped quotas and output every cycle
  I12  PASS  no economic softlock: an empty Stock can rebuild drill, smelter, kiln and assembler within one Day
  I13  PASS  Night 1 is gentle (scripted events, no losses) and every profile meets the Visitor or its glimpse by Night 4
  I14  PASS  the Gland tap is a real bargain: tapped reference still meets quotas but runs >=10 Attention hotter by Dusk 4
  I15  PASS  night delivery is clearly the better strategy: reference ends every cycle >=0.5 quota-units of slack above a Day-only deliverer
  I16  PASS  a Day-only deliverer who keeps production running can still meet every quota, but never comfortably (margin <= 0.35)
  I17  PASS  the night cannot be skipped entirely: Day delivery with production idled at night misses a quota (without terminating inside the MVP)
  S1   PASS  data schema, enums and cross-references
RESULT: 18/18 PASS
```
<!-- APPENDIX-A-END -->
