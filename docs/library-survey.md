# Library survey

Verified 2026-12-07 against each repository's default-branch commit, `Package.swift`, license text, README and relevant sources, using GitHub's API and shallow clones outside this checkout. Dates below are the latest commit's UTC **committer date**, not release dates or GitHub's repository update timestamp. All eight repos were unarchived. Links to manifests, licenses and commits pin the inspected revision.

**Adopt** means a preferred choice for the next relevant implementation; **maybe** needs a focused spike; **skip** means no useful migration now. This is a documentation-only survey: no dependencies or build settings have changed. iOS 17 assessments below come from manifests/source inspection, not an iOS build or device test. Select a compatible tagged release before adoption; default-branch toolchain requirements can exceed those of releases.

## Where libraries could help

- **Lighting / LOS / shadows:** `MarrowSim/Sources/MarrowSim/World/VisionField.swift` implements integer-crossing grid rays, corner-seam blocking, per-lamp attenuation and remembered tiles. `Render/VisionShader.swift`, `VisionTextureUpload.swift` and `VisionFootMask.swift` composite that data with an analytic cone and tall-sprite foot visibility. `Game/VisionSpikeScene.swift` and `VisionSpikeView.swift` contain rendering/benchmark scaffolding. Generic light gradients or shadows do not provide those gameplay semantics.
- **Map authoring/loading:** `Render/TileLayer.swift` builds palette/placeholder `SKTileMapNode`s; `MarrowSim/.../World/TileGrid.swift` derives terrain/features from JSON, and `Content/ContentFiles.swift` defines the schema. `DarkSlice.swift` also hard-codes slice geometry. A Tiled loader can save art/layer/object import work, but needs an adapter to the existing simulation data.
- **Pathfinding:** `MarrowSim/.../Sim/DarkSlice.swift::nextTileOnRoute` is a hand-written, four-neighbour BFS from the goal with a fixed east/south/west/north tie order. `Simulation.swift::walk` is axis-separated collision movement. A graph package could replace the BFS or support future routing; it must preserve tie-breaking and collision rules.
- **ECS / containers:** `Factory/FactoryTypes.swift`, `FactorySimulation.swift` and `FactoryBelts.swift` use structs, dictionaries, ordered building IDs and explicitly staged belt transfers. There is no generic ECS. Containers can help queues (`FactorySimulation.takeOutput` removes the first belt item) and future search frontiers; an ECS migration would touch replay/hash semantics and transport arbitration.
- **Audio:** `Game/DarkSliceScene.swift` displays `DarkSlice` caption events; it has no audio engine to replace yet. A library could accelerate layered machine loops and horror cues. Captions and cue timing should continue to originate from simulation events.
- **UI / input / shell:** `Game/WalkHUD.swift` lays out SwiftUI panels from content rectangles; `FloatingStick.swift` draws the stick, while `MarrowSim/.../Sim/SliceTouchControls.swift` handles touch ownership. `App/RootView.swift` owns an explicit stable `SKView` bridge and boot/error views. Library helpers might speed menus or effects, but replacing this bridge could reintroduce scene-lifetime/frame-pacing bugs. `Content/` already uses Codable with domain validation; the seeded RNG, fixed ticks, factory rules and state hashing are small, game-specific systems worth retaining.

## Verified candidates

| Candidate | What it replaces or speeds up | Maintenance: last commit (UTC) | License | SwiftPM / iOS 17 / Linux | Recommendation |
|---|---|---|---|---|---|
| [Swift Collections][collections] | Queue/container plumbing: `Deque` for FIFO work, `BitSet` for explored/remembered tiles, ordered collections for explicit traversal. | [2026-11-30][collections-commit]; recent Swift project development. | [Apache-2.0 with Swift exception][collections-license] | [SPM][collections-package]; no minimum OS floor, iOS 17 eligible. Pure Swift, Linux-compatible. Main manifest requires Swift 6.4; a Swift 6.2 alternate manifest exists. | **Adopt** stable modules when implementing container work. Profile before changing tiny belt buffers; the BFS already uses an efficient array/head-index queue. Preserve insertion order and never depend on hash iteration. Choose a release matching both CI and Linux toolchains. |
| [MSKTiled][msktiled] | Tiled `.tmx` art/layer import into native `SKTileMapNode`, plus object parsing; reduces custom map-loader work around `TileLayer`. | [2025-11-26][msktiled-commit]; over a year without commits, small project. | [MIT][msktiled-license] | [SPM][msktiled-package], Swift 6.0; manifest declares no platforms. README claims iOS 10.3+; sources use SpriteKit/GameplayKit APIs available on iOS 17. Apple-only. | **Maybe**, first map-import spike. Native tile-map output fits this renderer. README installation mistakenly points to MoreSpriteKit; use this repo's manifest. Check TSX, flipped tiles, properties, compression and y-axis conversion with our assets. |
| [SKTiled][sktiled] | More extensive TMX/TSX parsing, tile animations, object layers and properties, avoiding a bespoke Tiled importer. | [2025-10-21][sktiled-commit]; over a year without commits. | [MIT][sktiled-license] (verified text despite API reporting “Other”). | [SPM][sktiled-package], Swift 5.3, iOS 12 minimum: iOS 17 eligible. SpriteKit, no Linux. | **Maybe**, alternative if MSKTiled lacks required Tiled features. It uses its own tile/layer nodes, so test draw counts, y-sorting, foot masks and composite integration. Neither loader replaces authoritative sim LOS. |
| [SwiftGraph][graph] | BFS/Dijkstra and graph storage for the Visitor's `nextTileOnRoute` and future weighted routing. | [2026-10-18][graph-commit]; recent commit, long-lived project. | [Apache-2.0][graph-license] | [SPM][graph-package], Swift 5.0, no OS floor; iOS 17 eligible. Pure Swift, no package dependencies; README supports Linux (current workflow tests macOS). | **Maybe** when routing expands. Current compact grid BFS may be cheaper than materializing a whole graph. Use stable integer vertex/edge order and weights, and verify equal-cost paths against existing Visitor tests/replays. |
| [Fireblade ECS][ecs] | Generic entity/component storage and family queries instead of adding custom registries around factory/scene entities. | [2026-11-24][ecs-commit]; recent development, Linux workflow present. | [MIT][ecs-license] | [SPM][ecs-package], Swift 6.2, iOS 17 minimum, Linux supported. **Not pure Swift:** core target depends on `CFirebladeAtomics`; macro products also introduce SwiftSyntax. | **Skip** for MarrowSim: violates the pure-Swift dependency rule. App-only use remains possible, but a wholesale factory migration offers little immediate benefit and needs explicit deterministic ordering. |
| [AudioKit][audio] | Avoids writing mixer/player/environment-node plumbing for layered loops and positional horror cues; audio is currently absent. | [2026-07-26][audio-commit]; updated this year. | [MIT][audio-license] | [SPM][audio-package], Swift 5.9, iOS 13 minimum: iOS 17 eligible. Uses AVFoundation; app-only, no Linux. | **Maybe**, for a layered-audio spike. Start simple cues with SpriteKit/AVFoundation; use AudioKit when its player/mixer/spatial graph saves work. Map sim events to playback and captions without letting audio callbacks drive ticks or RNG. |
| [SwiftUI Introspect][ui] | Access to UIKit controls behind future SwiftUI settings/menu screens. | [2026-11-22][ui-commit]; recent development. | [MIT][ui-license] | [SPM][ui-package], Swift 6.2, iOS 13 minimum; README explicitly supports `.v17` introspection. Apple-only. | **Skip** now. No missing underlying-control customization was found. It does not replace HUD layout, touch arbitration or the explicitly owned `SKView`; reconsider for a concrete SwiftUI limitation. |
| [MoreSpriteKit][more] | Radial/linear gradient textures, buttons, animated labels and camera-shake actions could speed presentation polish. | [2025-02-12][more-commit]; nearly two years without commits. | [MIT][more-license] | [SPM][more-package], Swift 6.0, no declared OS floor; UIKit/SpriteKit sources fit iOS 17 APIs, not Linux. | **Skip** now. Small helpers overlap native nodes/actions; gradient textures provide neither occlusion nor fog memory. Randomized shake is presentation-only and must never feed simulation state. |

Both MSKTiled and MoreSpriteKit declare a SwiftLintPlugins package dependency even though their build-plugin attachment is commented out. Include that resolution/tooling cost when comparing them.

## Lighting decision

No maintained, permissively licensed SwiftPM **drop-in** replacement for this SpriteKit lighting/LOS/memory pipeline was verified in this search. MoreSpriteKit's gradients are cosmetic, and SKTiled's shader hooks still require the effect to be implemented. Apple's [SKLightNode](https://developer.apple.com/documentation/spritekit/sklightnode) can add sprite lighting and cast shadows on iOS 17; it is a useful cosmetic spike, but does not supply the deterministic grid field, remembered desaturation or foot-based visibility. Keep the current authoritative field and composite for now. Any alternative must pass the corner-leak, wall-face, memory and tall-sprite cases and the existing iPhone 12 CPU/GPU budget. This finding does not establish that no other suitable library exists.

## Top three next steps

1. **Swift Collections — adopt for the next container task.** Lowest integration risk and usable on both sides of the app/simulation boundary; retain canonical ordering and replay hashes.
2. **MSKTiled — prototype one authored room.** Biggest potential reduction in map/art pipeline work. Keep Tiled parsing in the app or an offline importer that emits validated canonical JSON; MarrowSim must load the same data on Linux without SpriteKit. Compare SKTiled if required features are missing.
3. **AudioKit — prototype machine loops plus a positional encounter cue.** Audio is an unimplemented part of the fear loop. Compare implementation effort with native audio before choosing it.

Before an eventual dependency change, pin a reviewed release/revision, retain required license notices, check transitive dependencies, and run MarrowSim's Linux tests and seeded replay checks. Preserve the current neighbour order, fixed tick schedule and seeded RNG; neither pure Swift nor Linux support alone guarantees determinism. Apple-only packages belong in the XcodeGen app graph. No package is added by this survey.

[collections]: https://github.com/apple/swift-collections
[collections-commit]: https://github.com/apple/swift-collections/commit/1fafba0208bc3daf47ecd707fc41d2f40c4337e7
[collections-package]: https://github.com/apple/swift-collections/blob/1fafba0208bc3daf47ecd707fc41d2f40c4337e7/Package.swift
[collections-license]: https://github.com/apple/swift-collections/blob/1fafba0208bc3daf47ecd707fc41d2f40c4337e7/LICENSE.txt
[msktiled]: https://github.com/sanderfrenken/MSKTiled
[msktiled-commit]: https://github.com/sanderfrenken/MSKTiled/commit/cc71fd23d808f9444aac774188874d09ba949fc0
[msktiled-package]: https://github.com/sanderfrenken/MSKTiled/blob/cc71fd23d808f9444aac774188874d09ba949fc0/Package.swift
[msktiled-license]: https://github.com/sanderfrenken/MSKTiled/blob/cc71fd23d808f9444aac774188874d09ba949fc0/LICENSE
[sktiled]: https://github.com/mfessenden/SKTiled
[sktiled-commit]: https://github.com/mfessenden/SKTiled/commit/c0a15392bbfa8e5c307caa68e46ae5cd66720aa6
[sktiled-package]: https://github.com/mfessenden/SKTiled/blob/c0a15392bbfa8e5c307caa68e46ae5cd66720aa6/Package.swift
[sktiled-license]: https://github.com/mfessenden/SKTiled/blob/c0a15392bbfa8e5c307caa68e46ae5cd66720aa6/LICENSE.md
[graph]: https://github.com/davecom/SwiftGraph
[graph-commit]: https://github.com/davecom/SwiftGraph/commit/b57b2e42f34bf7b39131d62c5e7ffc6d837cd944
[graph-package]: https://github.com/davecom/SwiftGraph/blob/b57b2e42f34bf7b39131d62c5e7ffc6d837cd944/Package.swift
[graph-license]: https://github.com/davecom/SwiftGraph/blob/b57b2e42f34bf7b39131d62c5e7ffc6d837cd944/LICENSE
[ecs]: https://github.com/fireblade-engine/ecs
[ecs-commit]: https://github.com/fireblade-engine/ecs/commit/141512026cf8cff30ece9355c0b43d7a20798c54
[ecs-package]: https://github.com/fireblade-engine/ecs/blob/141512026cf8cff30ece9355c0b43d7a20798c54/Package.swift
[ecs-license]: https://github.com/fireblade-engine/ecs/blob/141512026cf8cff30ece9355c0b43d7a20798c54/LICENSE
[audio]: https://github.com/AudioKit/AudioKit
[audio-commit]: https://github.com/AudioKit/AudioKit/commit/c358c15fdcdd0e78c4b4988f5c532c7cfb5c2eeb
[audio-package]: https://github.com/AudioKit/AudioKit/blob/c358c15fdcdd0e78c4b4988f5c532c7cfb5c2eeb/Package.swift
[audio-license]: https://github.com/AudioKit/AudioKit/blob/c358c15fdcdd0e78c4b4988f5c532c7cfb5c2eeb/LICENSE
[ui]: https://github.com/siteline/swiftui-introspect
[ui-commit]: https://github.com/siteline/swiftui-introspect/commit/ddf684942927ff2768b08b7124ee101311411327
[ui-package]: https://github.com/siteline/swiftui-introspect/blob/ddf684942927ff2768b08b7124ee101311411327/Package.swift
[ui-license]: https://github.com/siteline/swiftui-introspect/blob/ddf684942927ff2768b08b7124ee101311411327/LICENSE
[more]: https://github.com/sanderfrenken/MoreSpriteKit
[more-commit]: https://github.com/sanderfrenken/MoreSpriteKit/commit/7bb42ccac7240af17291502571d172d7cdce8c24
[more-package]: https://github.com/sanderfrenken/MoreSpriteKit/blob/7bb42ccac7240af17291502571d172d7cdce8c24/Package.swift
[more-license]: https://github.com/sanderfrenken/MoreSpriteKit/blob/7bb42ccac7240af17291502571d172d7cdce8c24/LICENSE

## Adopted: MSKTiled

The station room is authored in Tiled and loaded with MSKTiled. See [tiled-station.md](tiled-station.md) for the pin, the parser limits and the authoring contract.
