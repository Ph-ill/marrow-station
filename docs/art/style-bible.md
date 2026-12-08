# Marrow Station — Art Style Bible

Locked look for the iPhone MVP ("First Shift"). Phill picked **pixel art** (7 Dec 2026, America/Chicago). This file is the source of truth for production art. It follows `gdd-v4.md` §2, §10 and §12.4, and `data/ui.json`.

**Sources:** this bible, `palette.hex`, `palette.gpl`, `palette.png`. Mood tests in `/workspace/gdd/art-tests/` are lighting studies only — they bake a flashlight cone and are not production references.

**Pipeline:** author or generate in PixelLab or Retro Diffusion against this palette, then run `palette_check.py`. Devvo generates or prompts; Phill approves the look.

**Change, 7 Dec 2026 (America/Chicago):** the camera is locked to **Factorio-style 3/4**, replacing the earlier true top-down draft. The world stays a square 32 px grid under a top-down camera — not isometric diamonds. Ground tiles are flat and top-down-ish; characters and buildings are drawn slightly from the front so front faces show and tall sprites overhang upward past their footprint. Directional buildings are authored in four facings; a 90° engine rotation of a 3/4 sprite is not valid. See §2, §4 and §9.

---

## 1. Locked palette (24 colours)

Do not add, drop or substitute colours. Names are stable IDs. Hex values are also in `palette.hex` and `palette.gpl`. Swatch: `palette.png`.

| Hex | Name | Role |
|---|---|---|
| `#120809` | void | Unseen / memory backdrop. Locked by `ui.vision.memory.unseenColour`. Not a sprite fill; the vision shader uses it for never-seen tiles. |
| `#0A0606` | ink | 1 px outlines, cracks, deepest recesses. Darker than void so silhouettes hold. |
| `#1C0E10` | marrow | Darkest walkable maroon-black ground. |
| `#2E1618` | flesh | Base flesh terrain (Core, Shallows, default open ground). |
| `#4A2426` | bruise | Mid flesh, shaded cartilage, growth Fuzz shadow. |
| `#7A584E` | cartilage | Dry cartilage, tendon, Ribs ground variation. |
| `#5A1824` | vein | Dark flesh-ore, wet tissue, growth Vein body. |
| `#8A2838` | pulse | Vein mid-tone, growth Vein / Mass mid. |
| `#C44858` | raw | Pulse highlight. At most 1–2 px per tile. |
| `#2A2626` | rock_shadow | Rock and cliff shadow, Mass core, iron recesses. |
| `#4E4A4A` | rock | Rock body, impassable stone. |
| `#7A7470` | rock_hi | Rock edge, dry stone highlight. |
| `#C4B49A` | bone | Calcite ore, dry bone, wreck ceramic, log slip. |
| `#6A3A28` | rust | Ferrite ore, rust stains, copper wire cargo. |
| `#C8A040` | tallow | Tallow ore and fat. Duller than lamp sodium. |
| `#3A2A1C` | scorched | Burned ground after Torch (`events.growth.scorchSec`). |
| `#2C2A28` | iron | Machine body, Hab walls, Hatch shell, mast. |
| `#5C5854` | steel | Machine mid, plates, gears. |
| `#8A8680` | steel_hi | Flat machine-edge highlight. **Not light.** Silhouette edge. |
| `#E8A020` | sodium | Emissive source pixels only: lamp glass, burner flame, flare, floodlight lens. |
| `#F0C860` | sodium_core | Hottest 1–2 px of a light source or flame. |
| `#6E8A28` | ichor | Gland, Weeping wet sheen, organ accent. The only green. No Ichor *item* in the MVP (`later.md`). |
| `#A8B05A` | lime | Lime cargo and kiln product. Distinct from ichor. |
| `#E8B448` | teletype | HUD, teletype, telemetry glyphs, map pins. Amber, so ichor stays unique. |

Teletype is amber, not phosphor green, so it matches the sodium lamps and does not collide with ichor.

---

## 2. Camera

- **Factorio-style 3/4** (locked 7 Dec 2026, America/Chicago). The camera is orthographic and top-down over a **square 32 px grid**. Sprites are drawn slightly from the front: front faces are visible, and tall objects extend upward past their footprint. This is PixelLab / RPG `low top-down` (~20°), not a true 90° overhead view, not a side view, and **not isometric** (no diamond tiles, no 2:1 staggered grid).
- **Ground tiles** stay flat and top-down-ish (a Wang 32×32 floor, no walls, no baked height). **Characters and buildings** show volume and height.
- North is the top of the PNG. Map data in `map.json` uses origin top-left, x right, y down. Author art the same way; the engine maps it into SpriteKit.
- **Y-sorting and overhang.** Each entity has a footprint in tile space (player 1×1, a 64 px drill 2×2, and so on). The sprite canvas may be taller than that footprint; opaque pixels may overhang **north / upward only**, covering tiles behind the entity. Anchor the footprint at the **bottom** of the PNG, with transparent padding above (and on the sides if the canvas is wider than the footprint). Do not let opaque pixels hang south of the footprint, and keep east/west overhang to a minimum so neighbours do not z-fight. The engine y-sorts by the **south edge** of the footprint (and a stable tie-breaker), not by the top of the sprite.
- **Directional buildings** (drill output, belt heading, splitter ports, floodlight aim, underpass mouth, and any other machine whose silhouette or ports change with heading) are authored in all **4** facings: N, E, S, W. A 90° rotation of a 3/4 sprite does not produce a correct other side, because the front face and top foreshortening would land on the wrong edges. Symmetric upright props (a vertical lamp, mast, or ring) may stay a single sprite. Default stills are drawn **east-facing** so naming stays consistent with older notes.
- The player is authored in all **8** directions (N, NE, E, SE, S, SW, W, NW). Do not derive diagonals by rotation.
- The walk camera stays centred exactly on the player, independent of aim. Walk zoom is `ui.camera.walkZoom` (day 0.8, night 0.8 magnification; SpriteKit camera scale 1.25). The slice always uses night tuning. On the configured 750×369 frame, watched Visitor feet and at least a 20×15 pt body section remain on screen at every aim; the head may clip at vertical aims. HUD and controls keep their screen size. Art does not change with zoom.

---

## 3. Grid, density and filtering

- One tile is **32 px**, displayed at `ui.camera.tilePt` = **32 pt**, nearest-neighbour. On an iPhone 12 (@3x) one texel is three physical pixels. That is intended.
- Provide **one** pixel density only. No `@2x` / `@3x` variants, no mixed resolutions in one sheet, no pre-upscaled "pixel-style" illustrations.
- Width and height of every production PNG must be a multiple of **16** (the subgrid). Flat tiles (terrain, growth, belts, spots, deco, cliffs) must be a multiple of **32** on both axes. Overhanging sprites (player, buildings, Hab, Hatch, Gland) must have a footprint width that is a multiple of **32**; height may be taller (still a multiple of 16). A 32×48 player canvas is legal. If a generator only emits squares, 48×48 or 64×64 is acceptable; prefer padding a 48×48 player to 64×64 for shipping when practical.
- Item icons and cargo are **16×16**. UI button icons are **32×32**, drawn in 56 pt HUD buttons.
- No anti-aliasing. No gradients. No dither that invents off-palette colours. Alpha is **0 or 255** only (no soft edges).
- `SKTexture` / atlas filtering is `.nearest`. Never bilinear on gameplay art.

---

## 4. Lighting: no baked scene light, self-shading is fine

The vision shader already lights the world (§12.4). One `SKShader` on every layer samples a vision texture: R = light × line of sight, G = remembered. The flashlight cone is an analytic soft edge (`ui.vision.coneSoftEdgeTiles` = 0.6 tiles), not a sprite. Memory fade (`brightness` 0.35, `desaturate` 0.7) is also a shader. Light levels (`lit` 0.5, `dim` 0.15) are uniforms.

Therefore:

- No baked flashlight cone, no ground halo, no **cast drop shadows** on the floor, no ambient occlusion washes on the ground, no rim light from a lamp off-sprite. The vision shader already lights the scene.
- **Self-shading on the sprite is allowed** (a darker side on a drill housing, a little form shade on the operator). That is local volume, not scene lighting. `steel_hi` remains a material edge, not a light source.
- Ground tiles stay flat, almost unlit. Do not bake a light direction into the floor.
- **Emissive exception:** `sodium` and `sodium_core` may appear only on the source itself — lamp glass, burner or Burner Ring flame, flare, floodlight *lens*. At most a few pixels. Never a glow on the ground around them. The floodlight *beam* (`beamDeg` 90, `lightRadius` 9) is shader, not art.
- Process heat (smelter / kiln mouth) may use 1–2 px of `tallow` or `sodium` *inside* the machine opening, not as a floor spill.
- Do not author pre-faded "memory" tiles or pre-dimmed "dark" variants. One set of sprites; the shader darkens them.

---

## 5. Outline rules

- Machines, the player, items, props and creatures: a **1 px `ink` (`#0A0606`)** outline around the silhouette.
- No coloured outlines, no 2 px outlines, no outline on interior detail unless a gap would collapse at 32 px.
- Terrain tiles: outline only at a **type boundary** (flesh against rock, scorched against flesh). Do not outline every tile edge — that seams in a field.
- Growth overlays sit on transparent backgrounds and use an ink outline where the growth meets empty air, not a boxed 32 px border.
- Keep the outline inside the sprite's pixel grid (no anti-aliased outline).

---

## 6. Silhouette and readability in darkness

Pillars: *Light is the border*; *Hear it before you see it. Show effects, hide causes*; *Precise machines, vague planet* (`gdd-v4.md` §2). Tone: body horror through texture, never gore; never a creature in full (§10).

- A machine must still read as a machine when the sprite is drawn at **25% brightness** on `void`. Test this before shipping a sheet. The `steel_hi` edge and ink outline are what carry the shape.
- Terrain must stay quieter than machines: flesh and marrow are close in value so a belt or drill pops.
- `raw` and `sodium_core` are accent pixels, not fills.
- The player silhouette uses a **32 px wide** footprint and may be taller (32×48 is the target; a 48×48 or 64×64 square canvas is fine if the body stays about one tile wide). In 3/4 the helmet, shoulders and chest are visible from the front; the south view is the most readable. No huge head that hides the aim.
- Feeders and the Visitor are **partial only**: a limb, a mass at the cone tip, a wet glint. No full body, no face, no gore showcase.
- Items on a belt (16 px, two per tile at `itemsPerTile` 2) must remain distinct by colour block, not by fine detail.

---

## 7. Autotile templates

Two templates, used on purpose:

**Terrain — Wang 2-edge, 16 tiles.** Index bits: `N=1, E=2, S=4, W=8`. Tile `0` is an isolated patch of the *upper* terrain in a field of the lower; tile `15` is a solid upper field. This matches PixelLab's `POST /create-tileset` (16 tiles, `transition_size` 0) and Retro Diffusion tileset modes. Use `transition_size` 0 so the set stays flat top-down, not a raised bank.

Sets:

- `terrain_flesh` — lower `marrow` / upper `flesh` (Core, Shallows, default open).
- `terrain_wet` — Weeping; flesh with `ichor` and `vein` sheen.
- `terrain_rock` — rock over flesh.
- `terrain_scorched` — scorched over flesh (Torch residual).
- `terrain_cliff` — impassable borders and abyss edge (rock / void). The abyss interior can be empty (`void` via the shader), not a tiled fill.

Loose deco (not autotiled): 8 `deco_cartilage` tiles for the Ribs, 8 `deco_fat` tiles (tallow speckles) for Fat Fields.

Resource spots are **2×2 overlays** (`64×64`, 4 pulse frames), not autotiles. A drill covers a spot footprint exactly (`map.json`).

**Growth — blob 47, one set per stage (Fuzz, Vein, Mass).** 8-neighbour bitmask, corners count only when both adjacent edges are present (standard blob reduction), indices `00`–`46`. Transparent background, overlaid on terrain. Do **not** author 47×4 pulse frames (564 images). Author the 47 static tiles plus a 4-frame **32×32 pulse overlay** per stage, used on interiors. Pulse rate scales with Tier (see §8).

Wang packing for authoring: a 4×4 sheet (128×128) in index order 0–15, left to right, top to bottom. Blob 47 packing: an 8×6 sheet (256×192), indices 0–46, last cell empty — or 47 individual files, which SpriteKit prefers.

---

## 8. Animation frame counts and timings

Loop without a hitch frame. Playback rate, not a second sheet, is how sprint and limp differ.

| Asset | Frames | Rate / rules |
|---|---|---|
| Belt straight and corner | 8 per facing | **16 fps** (62.5 ms). One cycle shifts exactly one tile, matching `speedTilesPerSec` 2. Author all 4 headings for the straight belt and all 4 corner orientations; do not engine-rotate a 3/4 belt. |
| Drill (Working) | 8 | 12 fps powered. Unpowered uses the same frames at 3 fps (`unpowered.speedMult` 0.25). Plus 1 idle frame. |
| Smelter, kiln, assembler | 4 Working + idle + starved | 8 fps while Working. Starved / Idle is a still. Mouth may have 1–2 px process emissive. |
| Tallow burner / Burner Ring | 4 flame + 1 idle/empty | 8–10 fps while fuelled. Flame is source pixels only. |
| Lamp | 2 on + off + severed | On: 2-frame shimmer at 2–4 fps, 1 px `sodium_core` flicker. Off: no emissive. Severed: cracked glass, no emissive. Flicker event (3 flickers over 2 s) reuses these frames. Brownout shrinks radius in the shader; do not author a dim halo. |
| Power mast / Relay | 2 powered + 1 off | 2 fps tick. |
| Floodlight | on + off, 4 facings | Beam is shader. Author all 4 aim facings; do not engine-rotate the housing. |
| Hatch | closed, open, accepting ×2 | Accepting loops at 4 fps while the Hatch is taking quota (Dusk–Dawn). |
| Gland | 4 untapped + 4 tapped | Pulse rate follows Tier, same as growth. `ichor` accent. 3×3, 96×96. |
| Growth pulse overlay | 4 per stage | Dormant 2 fps, Stirring 4, Restless 6, Roused 8. |
| Resource spots | 4 | Same Tier-scaled pulse as growth. |
| Player walk | 8 dir × 4 | **10 fps** at `walkTilesPerSec` 4 (sim hypothesis in `sim_profiles.json`, not a locked game rule). Sprint: same sheet at 15 fps. Limp (Hurt / Bleeding): same sheet at 6 fps. |
| Player idle | 8 dir × 2 | 2 fps breathe. |
| Player Down | 2 | Prone, looping slowly. No health bar; this plus vignette and heartbeat carry the state. |
| Feeders (partial) | 4 | Only when the belt is in view; 2-frame glimpse if in the cone (`glimpseFramesIfInCone` 2). |
| Visitor (partial) | 2-frame glimpse + 4-frame crawl silhouette | Never a full body. Glimpse is 2 frames (`events.events#glimpse.act.frames`). |
| Prune swipe | 3 | Cutter auto-targets within 2 tiles. |
| Burn / flare entity | 4 | Torch is a 3×3 (`burnArea`); art may be a 32×32 tile flame stamped on the area. |
| Hold tendril | 4 | At the player's feet on a Dark tile; the Hold telegraph is also haptic and vignette. |

---

## 9. File naming, sheets and SpriteKit atlases

Pattern: `{kind}_{name}_{state?}_{dir?}_{frame?}`. Frames are two-digit, zero-padded, starting at `00`. Directions: `n`, `ne`, `e`, `se`, `s`, `sw`, `w`, `nw`.

Examples:

```
terrain_flesh_00.png … terrain_flesh_15.png
growth_fuzz_00.png … growth_fuzz_46.png
growth_fuzz_pulse_00.png … growth_fuzz_pulse_03.png
spot_ferrite_00.png
belt_straight_00.png … belt_straight_07.png
belt_corner_00.png … belt_corner_07.png
building_drill_e_idle.png
building_drill_e_00.png … building_drill_e_07.png
building_drill_n_idle.png
building_lamp_on_00.png
building_lamp_off.png
building_lamp_severed.png
hab_exterior.png
hab_interior.png
player_walk_e_00.png … player_walk_e_03.png
player_idle_s_00.png
player_down_00.png
item_ferrite_ore.png
item_c7.png
vfx_feeders_00.png
vfx_visitor_glimpse_a_00.png
ui_glyph_held.png
ui_btn_context.png
```

**Atlas grouping** (keeps draw calls down; budget is ≤ 60, `gdd-v4` §12.5):

```
Resources/Atlases/Terrain.atlas/
Resources/Atlases/Growth.atlas/
Resources/Atlases/Belts.atlas/
Resources/Atlases/Buildings.atlas/
Resources/Atlases/Items.atlas/
Resources/Atlases/Actors.atlas/
Resources/Atlases/VFX.atlas/
Resources/UI/          # SwiftUI / HUD, loaded individually
```

Xcode Texture Atlases pack the PNGs. In code: `SKTextureAtlas(named: "Buildings")`, `atlas.textureNamed("building_drill_e_00")`. Names in the atlas are the filenames without extension.

Conventions:

- Keep a **full, untrimmed canvas** so alignment stays on the grid. Flat tiles are square (32×32, and so on). Buildings use the footprint size as the width (64×64, 96×96, 128×128) and may be taller than they are wide. The player target is **32×48** (32-wide footprint, overhang up); 48×48 or 64×64 is acceptable from a square generator, with feet anchored at the bottom of the canvas.
- Transparent PNG, premultiplied alpha. Flat tile files have no extra padding. Overhanging sprites pad *above* the footprint, not below it. If you author a sheet, cells share one canvas size, are tight (0 px gap), and sit on the 16 px subgrid.
- Animation frames share canvas size and footprint. `SKAction.animate(with:textures:timePerFrame:)` in listed order. Place the sprite in SpriteKit so the footprint, not the tall canvas, sits on the tile; y-sort as in §2.
- One atlas per layer group, not one giant atlas, so night-only VFX need not occupy the day batch.

---

## 10. MVP asset list

Counts are **authored frames**. Directional buildings and belts include all 4 facings (N, E, S, W); a 90° engine rotation is not used for those sprites. The player is all 8 directions. "Groups" are rows you commission.

### Terrain and spots (96 + 12 = 108)

| ID | Asset | Size | Frames | Notes |
|---|---|---|---:|---|
| T1 | `terrain_flesh` | 32 | 16 | Wang 2-edge |
| T2 | `terrain_wet` | 32 | 16 | Weeping |
| T3 | `terrain_rock` | 32 | 16 | |
| T4 | `terrain_scorched` | 32 | 16 | |
| T5 | `terrain_cliff` | 32 | 16 | Impassable / abyss edge |
| T6 | `deco_cartilage` | 32 | 8 | Ribs deco |
| T7 | `deco_fat` | 32 | 8 | Fat Fields deco |
| S1–S3 | `spot_{ferrite,calcite,tallow}` | 64 | 4 each | 2×2 overlays, pulse |

### Growth (153)

| ID | Asset | Size | Frames | Notes |
|---|---|---|---:|---|
| G1–G3 | `growth_{fuzz,vein,mass}` | 32 | 47 each | Blob 47, transparent |
| G4–G6 | `growth_{fuzz,vein,mass}_pulse` | 32 | 4 each | Interior overlay |

### Logistics and production (80 + 108 = 188)

| ID | Asset | Size | Frames | Notes |
|---|---|---|---:|---|
| L1 | `belt_straight` | 32 | 32 | 8 frames × 4 headings |
| L2 | `belt_corner` | 32 | 32 | 8 frames × 4 orientations |
| L3 | `building_splitter` | 32 | 8 | Working / still × 4 facings |
| L4 | `building_underpass` | 32 | 8 | Mouth opening × 4 facings; no baked ground shadow |
| P1 | `building_drill` | 64 wide | 36 | 8 Working + idle, × 4 facings; canvas may be taller than 64 |
| P2–P4 | smelter, kiln, assembler | 64 wide | 24 each | 4 Working + idle + starved, × 4 facings |

### Power, light, core (27 + 14 = 41)

| ID | Asset | Size | Frames | Notes |
|---|---|---|---:|---|
| Y1 | `building_tallow_burner` | 64 wide | 5 | 4 flame + idle; one sprite if the body is symmetric |
| Y2 | `building_power_mast` | 32 | 3 | 2 on + off; symmetric upright, one sprite |
| Y3 | `building_lamp` | 32 | 4 | 2 on + off + severed; symmetric upright |
| Y4 | `building_burner_ring` | 32 | 5 | 4 flame + empty; symmetric |
| Y5 | `building_floodlight` | 32 | 8 | on / off × 4 aim facings; beam is shader |
| Y6 | `building_relay` | 32 | 2 | on / off; symmetric upright |
| C1 | `hab_exterior` | 128 | 1 | 4×4; door, 4 ports, tallow inlet |
| C2 | `hab_interior` | 128 | 1 | Enter / Inside |
| C3 | `building_hatch` | 64 | 4 | closed, open, accepting ×2 (Hatch A and B share art) |
| C4 | `building_gland` | 96 | 8 | 4 untapped + 4 tapped |

### Player, items, props (50 + 9 + 5 = 64)

| ID | Asset | Size | Frames | Notes |
|---|---|---|---:|---|
| A1 | `player_walk` | 32×48 | 32 | 8×4; 32-wide footprint, overhang up |
| A2 | `player_idle` | 32×48 | 16 | 8×2 |
| A3 | `player_down` | 32×48 | 2 | Same canvas as walk / idle |
| I1–I9 | items | 16 | 9 | ferrite_ore, calcite, tallow, plate, lime, gear, wire, c7, flare |
| R1 | `prop_wreck` | 32 | 3 | Variants; logs of gears |
| R2 | `prop_log` | 16 or 32 | 2 | Readable slip |

### Creatures, VFX, UI (29 + 27 = 56)

| ID | Asset | Size | Frames | Notes |
|---|---|---|---:|---|
| V1 | `vfx_feeders` | 32 | 4 | Partial only |
| V2 | `vfx_visitor_*` | 32–64 | 6 | 2-frame glimpse (2 poses) + 4-frame crawl silhouette |
| V3 | `vfx_sever_spark` | 32 | 4 | Lamp Sever |
| V4 | `vfx_prune` | 32 | 3 | |
| V5 | `vfx_burn` | 32 | 4 | |
| V6 | `vfx_flare` | 32 | 4 | Placed flare |
| V7 | `vfx_hold` | 32 | 4 | Tendril at feet |
| U1 | telemetry glyphs | 16 | 5 | Working, Idle, Starved, Held, Unpowered |
| U2 | HUD buttons | 32 | 10 | context, tool, sprint, build, map, walk, accept, rotate, cancel, exit |
| U3 | build-bar categories | 32 | 6 | Logistics, Extraction, Production, Power, Light, Growth |
| U4 | tool icons | 32 | 3 | cutter, torch, flare |
| U5 | day / quota / power | 32 | 3 | No health or Attention bar |

**Totals: 55 asset groups, 610 authored frames** (up from 463 because 3/4 directional buildings and belts now need 4 authored facings instead of one east sprite plus a 90° engine rotation). Plus a bitmap teletype font (optional; SwiftUI can set the teletype colour on a system mono font) and an app icon (excluded from `palette_check.py`).

Not art (shader, code or typography): flashlight cone, memory fade, Planned ghosts (tinted building sprites), health vignette, noise overlay, day-dial tick marks if drawn in code.

Cut from MVP (`later.md`): Tissue / Graft / Ichor item, Quiet and Fast drills, Battery, Anchor, Lime Wall, Salt, Storage Crate, Bloom, Drifters, Tallyman, Tremor, Burrower.

---

## 11. Prompt templates

Paste the **palette list** and the **shared negative** into every job. Force the palette when the tool allows it (`target_palette` is Pro-only on PixelLab tilesets and 8-direction / standard-mode characters; pixflux can take a `color_image`; Retro Diffusion can lock a palette). On the PixelLab trial, generate then quantize. Then run `palette_check.py`.

**Palette list (paste as-is):**

```
#120809 void, #0A0606 ink, #1C0E10 marrow, #2E1618 flesh, #4A2426 bruise, #7A584E cartilage, #5A1824 vein, #8A2838 pulse, #C44858 raw, #2A2626 rock_shadow, #4E4A4A rock, #7A7470 rock_hi, #C4B49A bone, #6A3A28 rust, #C8A040 tallow, #3A2A1C scorched, #2C2A28 iron, #5C5854 steel, #8A8680 steel_hi, #E8A020 sodium, #F0C860 sodium_core, #6E8A28 ichor, #A8B05A lime, #E8B448 teletype
```

**Shared negative:**

```
anti-aliasing, blur, soft edges, gradients, dither mush, drop shadow on the ground, baked flashlight cone, ground halo, rim light from off-sprite lamps, ground ambient occlusion, glow around lamps, isometric diamond tiles, 2:1 isometric, side view, true overhead 90-degree character, low-angle camera, photorealistic, 3D render, high-resolution illustration, textured painterly brush, gore, full monster, face, text, watermark, HUD, UI frame, mixed pixel sizes
```

### PixelLab

- Tilesets (flat ground): `POST /v2/create-tileset` or MCP `create_topdown_tileset`, `mode=standard` (trial / non-Pro), `tile_size` 32×32, `transition_size` 0, `shape_style=square`, `enhance=false`, `raggedness=0`. Standard always draws high top-down, which is correct for floors. **`target_palette` / `palette` is rejected on standard / trial** (HTTP 422: works with `mode=pro` only; Pro needs a paid Tier 1+ plan). On the trial, generate then quantize with `palette_check.py`. `lower_description` and `upper_description` only. Put the organic / “grass” terrain as the upper layer on a flat set.
- Player: MCP `create_character` `mode=v3` (2 generations at 16–90 px; 8 directions from text) with `size` 48 or 64 and `view=low top-down`. Or `POST /v2/create-character-with-8-directions`, `mode=standard` (1 generation, cheaper, but the canvas may expand ~40% — observed 48×48 from a 32 request) and `view=low top-down`. `outline=single color black outline`, `detail=medium detail`, `isometric=false`. Self-shading is fine; no ground drop shadow. Do not send a `name` field on the REST 8-dir endpoint (422 extra_forbidden). `target_palette` is Pro-only on this family of tools; quantize after.
- From a still: `create_character` `mode=v3` with a south-facing reference, or `POST /v2/create-character-v3` (8 rotations) — no `target_palette` on that endpoint; quantize after, or rotate a palette-locked still. The reference must face the viewer straight on.
- Single objects (drill, belt segment): `create_image_pixflux` at 64 (or 32) with `view=low top-down`, `direction` for the facing, `isometric=false`, `no_background=true`, `outline=single color black outline`, optional `init_image` from an approved still (`init_image_strength` is inverted: ~300 is a subtle edit, ~150 a real one, ~50 keeps only composition). Pixflux can force a palette via `color_image`. `create_image_pixen` is cleaner on small sprites but has no init image or palette input; quantize after. Prefer `create-1-direction-object` / Pro Flash only if the trial allows them (they are expensive: 10–25 generations).
- Animate belts and Working machines from a locked still with `POST /v2/animate-with-text-v3` (no palette field — quantize).
- Always `POST /unzoom` before using an upscaled image as a reference.

**Tileset (flesh over plating):**

```
lower_description: flat top-down 32 pixel station deck plating, walkable iron and steel floor, 1px ink cracks, maroon-black dirt in the seams, no lamps, no cast shadows, no walls, no ledges
upper_description: flat top-down 32 pixel living-planet flesh and cartilage with patches of rock, maroon-black and bruise skin, dry cartilage ridges, no gore, no creatures, no walls, no ledges, no cast shadows
```

**Drill (64 px footprint, east-facing; canvas may be taller):**

```
Factorio-style 3/4 low top-down, square 32 pixel grid not isometric, 64x64 two-tile industrial mining drill, east-facing output, front and top of the machine visible, steel and iron body with modest self-shading, 1px #0A0606 outline, no drop shadow on the ground, no baked lamp light, no flashlight, no glow, game sprite, transparent background
```

**Player (standing, 8-dir, 32×48 or 64×64 canvas):**

```
Factorio-style 3/4 low top-down pixel art operator, 32 pixel wide footprint, taller than wide, helmet shoulders and chest visible from the front, worn dark station suit, small flashlight, 1px ink outline, modest self-shading, no drop shadow on the ground, no baked lamp light, readable silhouette, game sprite, transparent background
```

### Retro Diffusion

Lock the palette (upload `palette.gpl` or the hex list). Use a Factorio-like 3/4 / low top-down horror style (not isometric diamonds, not true overhead characters), true pixel grid, 32 or 64 px, with 32×48 allowed for the player. `My Styles` once a handful of Phill-approved images exist. Tileset mode for Wang floor sets; 8-dir rotate and Advanced Animations from a locked still. Author 4 facings for directional buildings rather than rotating a 3/4 still. Run the Pixel Art Fixer on anything that is only "pixel-style". Same prompts as above, plus the palette list and shared negative.

---

## 12. QA checklist

Run in this order. A sheet does not ship until every line is yes.

1. `python3 gdd/art/palette_check.py path/to/pngs` exits 0. Every visible RGB is in `palette.hex`. Alpha is only 0 or 255. Sizes are on the 16 px subgrid, and tile-family names are on the 32 px grid.
2. If a generator drifted, quantize to the locked palette (nearest RGB, no dither) and re-run the checker. Do not hand-pick substitutes.
3. Nearest-neighbour 4× zoom: no mush, no mixed texel sizes, no stray off-grid pixels.
4. Outline is 1 px `ink` on entities; terrain is outlined only at type boundaries.
5. **Silhouette at 25% brightness** on a `void` background: machines and the player still read; growth still reads as a wound, not as a creature.
6. No baked cone, halo, ground light, or cast drop shadow on the floor. Modest self-shading on a character or machine is allowed. Emissive pixels exist only in the slots in §4.
7. Autotile stamp test: a 3×3 and a 4×4 of each Wang set, and a blob-47 growth patch, with no broken corners or double outlines at seams.
8. Animation loops on frame 0 without a hitch. Belt 8-frame cycle travels exactly one tile.
9. Every directional building and belt has all 4 authored facings. Do not ship a 3/4 sprite that is only engine-rotated. Symmetric upright props may stay a single sprite.
10. 8-dir player shares volume, palette and outline weight. Diagonals were authored, not rotated.
11. Items read on a moving belt at 16 px. Cargo colours do not collide (lime ≠ ichor, tallow ≠ sodium).
12. Creatures are incomplete. No gore showcase.
13. SpriteKit atlas names match §9. Filtering is nearest. Draw-call grouping still plausible for the §12.5 budget.
14. No text, watermark or HUD chrome in a gameplay sprite.

App icons and marketing art are exempt from the checker (filename contains `appicon` or `marketing`).

---

## 13. Checker

```
python3 /workspace/gdd/art/palette_check.py                  # all PNGs under art/
python3 /workspace/gdd/art/palette_check.py path [path ...]
```

Exit 0 on success, 1 if any PNG fails, 2 on usage or a missing palette. The palette file defaults to `palette.hex` beside the script.

---

## 14. UI: Suture (locked 7 Dec 2026)

Phill chose Concept 2, "Suture". The HUD is a surgical field: bone-coloured cured hide (panels) held to a dark body with thread, with bone knobs for buttons. It gets sicker every night, but the numbers on it never lie. Files: `ui-v2/` (renders `suture-night1..5.png`, `suture-build-mode.png`, `suture-stages-sheet.png`), parts in `ui-v2/parts/` and `art/library/ui/`, layout locked in `data/ui.json`.

### 14.1 Materials
| Material | Used for | Colours |
|---|---|---|
| Cured hide | panel and plate faces: flat, with sparse speckle | bone `#C4B49A`, speckle cartilage `#7A584E` |
| Hide edge | panel border and stitch line | marrow `#1C0E10`, ink `#0A0606`, cartilage |
| Thread | stitches, popped-stitch loops | ink, cartilage, vein |
| Bone knob | all round buttons, stick nub | stage knob sprite; icon carved into the face (marrow groove, cartilage lip) |
| Flesh / wet | Night 3+ rims, blister, growth | vein `#5A1824`, pulse `#8A2838`, raw `#C44858`, tallow `#C8A040` for pus/yellow highlights |
| Teletype | selected build category brackets, messages | teletype `#E8B448` (brackets only; message text is ink on bone) |

Palette tokens are the 24 in section 11, no others. Every UI render is checked with 0 off-palette colours.

### 14.2 Fonts (free/OFL only)
- **Marrow Scratch** (`library/ui/ui_font_marrow_scratch/raw/ui_font_marrow_scratch.ttf` plus atlas): PixelLab `create_font`, 16 px glyph cell. For all numbers, the quota and the transmission message.
- **Courier Prime Bold** (SIL OFL): labels (`NIGHT n/5`, `DAWN t`, `HATCH A`, `FE 64 CA 0`, `PU`, button verbs, build-tag text). 11 pt, drawn at 3x without anti-aliasing so edges stay crisp and on-palette.
- Numbers are never jittered at any stage. Only the message text and labels near the edge may wobble from Stage 4.

### 14.3 Grid and sizes
- Frame 750 x 369 pt after safe areas (3x export 2250 x 1107). Outer margin 8, gutter 8. Nothing but cosmetic growth, veins and thread loops may cross the frame edge. Control art stays within x 8..742 and y 8..361 (audited).
- Hit rects 56 pt (`data/ui.json` `minTouch` and `input.buttonGrid.buttonPt`; Apple minimum is 44). Panels and plates have 56 pt hit rects even where the art is shorter (prompt plate art 40 tall, Exit plate art 48 tall). The layout is applied in `data/ui.json` (7 Dec 2026) and checked by schema S1. Knob sprites 64 px visual, grid pitch 68 (gap 8 or more between knobs, audited 7-17 px by eye and by overlap test; none overlap).
- Panels 240 x 114 (quota, power), strip 238 x 68, prompt plate 136 x 40, exit plate 88 x 48, build tag 164 x 56, walk pad 112 x 112.
- Text sizes: labels 11 pt minimum (Courier 11), numbers 16 px Scratch glyphs, blister `x1.5` at 11 pt on a 56 x 24 blister.
- Every symbol keeps a number beside it: the 5-knot progress track has `NIGHT n/5`, the vertebra spine has `lo/sup` and `PU`, the tallow drop has `n/200`.

### 14.4 Nine-slice parts
Interiors are flat fills, never stretched or mirror-tiled (mirror tiling made symmetric faces). Corners come from the generated source, edge bands are tiled with flips, and the interior is flat bone plus speckle.

| Stage | Panel source | Slice insets (L,T,R,B px) | Knob source |
|---|---|---|---|
| 1 | `ui_panel_hide_night1_clean` cand01 | 10 | `ui_button_bone_knob_night1_dry` cand15 |
| 2 | `ui_panel_hide_night1_clean` cand00 | 12 | `..._night1_dry` cand00 |
| 3 | `ui_panel_stitched_hide` cand02 | 16 | `ui_button_bone_knob` cand13 |
| 4 | `ui_panel_hide_night4_popped` cand00 | 30 | `ui_button_bone_knob_night5_swollen` cand06 |
| 5 | `ui_panel_hide_night4_popped` cand03 | 30 | `..._night5_swollen` cand09 |

Content must stay at least the inset plus 4 px inside the panel (Stage 4/5: 34 px, so a 240 x 114 panel leaves 172 x 46 for content. Stage 4/5 lay the content out tighter, so do not add rows). Thin plates (strip, prompt, exit, build tag) reuse the same slices with the same insets. Cleaned parts: `ui-v2/parts/clean/suture_*` (each panel has a JSON with its insets).

### 14.5 Stage-by-stage rules (Night n uses Stage n; build mode uses Stage 3)
| Stage | Hide and stitch | Knobs | Text | Extras |
|---|---|---|---|---|
| 1 Night 1 | clean cured hide, fine neat double stitch | pale dry bone | steady, flat vein-red blister stamp | none; two lamps lit, light at full strength |
| 2 Night 2 | stained corners, rounded dashed stitch | tan hide ring | steady | 1 popped stitch on a border, 1 faint vein at the frame edge |
| 3 Night 3 | wet, ragged edges, stitches tearing | wet red bone | message wobbles 1 px (not numbers) | blister swells to a wet ellipse, 2 popped stitches, 2 veins |
| 4 Night 4 | brown hide with red welling inside the frame | swollen knobs, plain faces | message and labels wobble 1 px | warped panel (1), 3 veins, one flesh growth at a panel corner |
| 5 Night 5 | swollen red frame, popped stitches | swollen, yellow-eyed | message and labels wobble up to 2 px | warp (2), 4 veins, three growths, spine shows overload in red |

Rules that never change: numbers are unjittered, ink on bone, 9.9:1. Growth and veins sit behind panels and knobs, and never cover a number, a hit rect or the quota. Each night adds roughly one new kind of damage, never removes information.

### 14.6 Contrast (WCAG, palette colours)
| Pair | Ratio | Use |
|---|---|---|
| ink on bone | 9.9:1 | numbers, labels on hide |
| vein on bone | 6.5:1 | brownout number, `PU!` |
| bone on vein | 6.5:1 | `x1.5` blister text (was 4.2:1, now above 4.5:1) |
| marrow on tallow | 7.6:1 | carved icon on swollen knob faces |
| marrow on bone | 9.2:1 | carved icon on dry knob faces |
Not measured: the world behind the HUD (placeholder); thread and vein overlays are decorative.

### 14.7 Do not
- Do not stretch a panel interior or mirror-tile it. Do not jitter a number. Do not put an icon on a knob face that has a crack through it (cand03, cand08 of the swollen set were rejected for this).
- Do not draw growth over the transmission strip. Do not show the strip in build mode.
- Do not put a label below 11 pt. Do not add a second knob size.
