# Marrow Station

A 2D pixel-art automation horror game for landscape iPhone, built in Swift and SpriteKit.

The default launch is the **M0.5 Dark slice**: left stick to walk, right drag to aim,
and hold **REPAIR** beside a severed lamp or the nightly broken relay for the
data-defined repair time. Each night sends you away from the lamp line to a dark,
reachable relay: fix it before Dawn or take a Down (three Downs end the run).
The relay emits no light; its red blink turns steady green when repaired. The HUD
shows relay status and an edge arrow points toward it when off-screen. The HUD
shows phase/night, health, and directional captions for the procedural placeholder
audio (no audio assets). The quiet station hum, Dusk siren, lamp snuff/cascade,
repair hum/chime, Visitor drone, Reach sting and wake gasp use AVAudioEngine.
Watching the Visitor silences its drone; looking away lets it grow louder as it
approaches. Audio respects the silent switch, and captions work even if audio
cannot start.
The slice uses 12 s Day / 6 s Dusk / 90 s Night / 6 s Dawn; encounter and Hold
timings use unchanged Content data. Play three nights to assess the fear loop.

**VISION SPIKE** opens M0.4; **M0.4 WALK** opens the original walk scene. Launch
`walkScene` for the original walk scene, or `walkRoundTrip` for its existing smoke
check. `MARROW_VISION_SPIKE=1` / `visionSpike` and `MARROW_AUTOBENCH=1` /
`autoBench` retain their existing spike and benchmark behavior.

## Layout

| Path | What it is |
|---|---|
| `project.yml` | XcodeGen spec. `MarrowStation.xcodeproj` is generated from it and never committed. |
| `App/` | SwiftUI shell: app entry, content boot, debug overlay, content-error screen. |
| `Game/` | SpriteKit scene, camera follow, floating left-thumb stick, input → `MarrowSim.Command`. |
| `Render/` | Palette loading and the placeholder tile layer (nearest-neighbour textures). |
| `MarrowSim/` | Swift package with the pure simulation (no Apple-only frameworks): Content decoding and validation, cycle clock, tile grid, seeded RNG, fixed 20 Hz tick. `Attention` is internal; the app sees `PlanetSigns`. |
| `data/` | **Single source of truth** for every tunable. A build phase (`scripts/copy-content.sh`) bundles `data/*.json` as `MarrowStation.app/Content/`; there is no other copy. |
| `model/` | Python balance harness. `python3 model/run_all.py` must print `OVERALL: PASS`. |
| `docs/` | `gdd-v5.md`, `art/style-bible.md`, `art/palette.hex` (bundled as the placeholder palette), `SIDELOAD.md`. |
| `scripts/` | Build-phase content copy, IPA packaging, the MarrowSim public-API check. |
| `.github/workflows/ci.yml` | CI, described below. |

## CI (every push and pull request)

- **Balance harness** (Ubuntu): `python3 model/run_all.py`, then fails if the committed `data/sim-output.txt` or `data/doc-refs.txt` changed (so GDD Appendix A can't go stale).
- **MarrowSim tests + unsigned IPA** (`macos-26`, Xcode 26.6 pinned with `xcode-select`):
  1. `swift test --package-path MarrowSim`, including parity checks against the harness output (phase lengths, quota table, Hatch rules, the Attention→Tier rule on every harness row, the map overview).
  2. `scripts/check_sim_api.py`: fails if any `Attention`/Tier symbol is public in MarrowSim.
  3. `xcodegen generate`, then `xcodebuild` for `generic/platform=iOS` with `CODE_SIGNING_ALLOWED=NO` and `CFBundleVersion` = the run number.
  4. Checks that `Content/` in the built app is byte-identical to `data/*.json`, and that the app is landscape-only.
  5. Packages `Payload/MarrowStation.app` into `MarrowStation-unsigned.ipa` and uploads it as an artifact (kept 30 days).

To install the IPA on an iPhone, see [docs/SIDELOAD.md](docs/SIDELOAD.md).

## Vision spike (M0.4)

A debug scene, not the campaign map: four placeholder tile layers, 1,000 y-sorted sprites, a night vision cone, two lamps and a rock wall. Tiles and sprites draw normally into one uncached `SKEffectNode`; a single vision shader runs when that world image is composited to the screen. This retains memory desaturation and the unseen colour, which a multiply overlay cannot reproduce. The cone is sampled in that composite shader; line of sight is a nearest-neighbour texture so light does not bleed through the wall. **FALLBACK** is the GDD fallback (the cone ignores per-tile line of sight).

Tall sprites carry their foot tile through a cached, nearest-filtered silhouette mask in draw order. The composite samples foot visibility, cone, light and memory for the whole sprite; a visible foot reveals its head across tile boundaries and a hidden foot keeps its head dark. The mask is rebuilt only when sprite layout changes, adds one texture read per composite pixel and requires no extra GPU pass or per-node shaders. Remembered pixels retain the faded/desaturated composite, including sprites; this spike does not snapshot static-only memory. The effect adds an offscreen world render and one composite; device measurements must establish whether the total delta fits the budget.

On a phone, open the walk scene and tap **M0.4** (under the power card). The overlay is the gate: cycle **SHADER → FALLBACK → OFF → SHADER**. Wait for a post-warmup **OFF** baseline, then return to SHADER or FALLBACK: **PASS** requires displayed fps ≥ 59 and `shader ≈` (mode GPU minus OFF GPU) ≤ 1.5 ms. Whole-frame GPU ≤ 1.5 ms is also a sufficient pass without a baseline. OFF keeps the same scene and motion with effects bypassed and the composite shader removed. `gpu n/a` is not a pass. CPU time and the simulator are not the gate. Drag to aim; **AUTO** rotates the cone; **WALK** returns to the game.

CI launches the same scene with `MARROW_VISION_SPIKE=1` (argument `visionSpike`), waits until it has rendered, and uploads `vision-spike-smoke.png`.

## Working without a Mac

- **Harness:** `python3 model/run_all.py` (Python 3, standard library only).
- **MarrowSim:** it is plain Swift with no Apple-only frameworks, so `swift test --package-path MarrowSim` also runs
  on Linux with a [swift.org toolchain](https://www.swift.org/install/linux/) (checked with Swift 6.4.3 on Ubuntu 24.04).
  `python3 scripts/check_sim_api.py` works there too.
- **App:** it needs the iOS SDK, so only CI builds it. Push a branch and download the artifact.

## Decisions

- **XcodeGen rather than Tuist.** With no Mac to open Xcode, the project has to come from a reviewable text spec.
  XcodeGen is one pinned binary that turns `project.yml` into a project in about a second. Tuist needs its own
  toolchain (mise) and compiles Swift manifests. It also adds caching and cloud features this project doesn't need.
  XcodeGen is also what the GDD already names (§4, §12.6).
- **Prefer libraries over hand-rolled code.** Prefer maintained, permissively licensed libraries distributed through SwiftPM wherever they save time and implementation work. MarrowSim must remain deterministic and build and test on Linux; any dependency there must be pure Swift and Linux-compatible. Keep Apple-only libraries in the app/render layers. See the [library survey](docs/library-survey.md) for verified candidates; MSKTiled is adopted for the station room.
- **No build caching for now.** Revisit SwiftPM and DerivedData caching when adopted libraries or measured build
  times justify it. Library use is allowed; caching is a separate build-time decision.
- **Tiled room.** MSKTiled loads the hand-authored station room. See [Tiled station](docs/tiled-station.md).
- **Determinism.** The simulation advances only in fixed ticks (20 Hz, at most 4 catch-up ticks per frame). Commands
  are applied at tick start, and all randomness comes from a seeded SplitMix64, so a seed plus a command log replays
  exactly (`SimulationTests`).
- **DarkSlice replays.** `DarkSlice.stateHash` fingerprints mutable state, including remembered tiles and tick outputs.
  `DarkSliceReplay` repeats logged inputs from a fresh slice and reports final and checkpoint hashes. A change in a
  golden hash means gameplay changed. Update it only on purpose and say so in the PR.
