# Tiled station prototype

Third-party libraries are allowed in the app. MarrowSim stays Foundation-only and Linux-testable.

## Library decision

[MSKTiled](https://github.com/sanderfrenken/MSKTiled) is MIT licensed and pinned in `project.yml` to
`cc71fd23d808f9444aac774188874d09ba949fc0`. The app uses `MSKTiledMapParser` directly,
so its camera, gestures and scene superclass do not replace the slice's controls or camera.
The upstream README's installation URL points to **MoreSpriteKit** by mistake; use the MSKTiled URL
in `project.yml`. The pinned manifest requires Swift 6 and declares SwiftLintPlugins as a dependency,
but its build plugin is disabled. No SKTiled fallback was necessary.

The parser supports finite orthogonal CSV tile layers and tile custom properties. It does **not** resolve
external TSX references. `scripts/export_station.py` embeds the authored TSX into the committed
`station-runtime.tmx`; MSKTiled parses and renders that file at runtime. The source `.tmx` and `.tsx`
remain normal editable Tiled assets. All resources are flattened to the bundle root as the parser expects.
The bundled `MSKTiled-LICENSE.txt` retains upstream's MIT notice.

## Room and authoring contract

Open `Art/station/station.tmx` in Tiled. This 49 × 26 cell room starts at global tile (26, 46),
with 32 px art scaled to the existing simulation tile size. It keeps the previous 572 walkable cells:
west-east lamp corridor, northern Hab, southern gallery, and a three-cell open doorway into the Hold.
Steel deck plates and grates, bulkhead faces, door jambs and hazard thresholds, Hab lockers,
maintenance workbenches and control machines, pipes, crates, floor litter and organic breach tiles
replace the abstract terrain. Doors are fixed open thresholds; they have no new simulation state.
Blocking machines and clutter occupy existing wall cells; small floor debris is walkable.
Existing player, Visitor and lamp art from `Art/placeholder` is retained.

- `Structure` is opaque ground and bulkheads. `Fixtures` adds cell-sized details.
- Hidden `Simulation` is canonical ground: wall (#), plating (.), Hold (H).
- Tile properties `ground` and `blocked` specify meaning; `#` blocks both movement and vision.
- `originX`/`originY` position the source map inside the existing 96 × 96 arena.
- Keep the Simulation layer hidden. Use unflipped tiles; tile flips, animation, group layers,
  infinite maps and non-CSV encodings are outside this prototype's exporter contract.

After a Tiled edit, run:

```sh
python3 scripts/export_station.py
python3 scripts/export_station.py --check
swift test --package-path MarrowSim
```

The exporter validates visible collision against Simulation, exports `stationRoom` into the existing
`data/map.json`, and embeds TSX for the app. Content validation rejects malformed rows; DarkSlice
uses those rows for both terrain collision and its VisionField. At startup, the app checks dimensions,
every Simulation tile and visible blocking properties against the JSON. CI checks export freshness,
bundled resources and the startup parity log. Regenerate the balance harness output and GDD Appendix A
when `map.json` changes, since its data hash covers the entire file.

`python3 scripts/generate_station_tiles.py` regenerates the original locked-palette placeholder sheet
and [unlit authoring preview](art/station-room.png). This optional art script requires Pillow;
the exporter and CI checks use only Python's standard library. The preview excludes actors and lighting.

## Rendering and validation limits

The two visible MSKTiled layers are attached once under `VisionMaterial.world`, below all actors,
so the existing composite lighting shader, occluders, foot masks and VisionRenderCheck remain in use.
Tile anchors and y inversion are explicit. MSKTiled's 1% tile expansion is reset to exact cell bounds;
textures use nearest filtering. Static fixtures stay inside blocked cells and do not need actor foot masks.
The camera-sized vision uploads and lamp/player/Visitor behavior are unchanged. The entire small room
is retained instead of rebuilding terrain whenever the camera window changes.

Linux validation covers Swift tests, exported geometry parity and the standalone lighting geometry check.
An iOS build and Metal pixel checks require macOS/Xcode; device frame pacing and visual acceptance remain
risks until exercised there. Existing CI VisionRenderCheck hard checks have not been weakened.
CI is not watched as part of this task.
