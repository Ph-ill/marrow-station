# Marrow Station art direction v2 · 11 December 2026

**For Phill’s approval.** V1 (7 December) set the square grid, three-quarter view, Suture HUD and 24 colours. Keep those. The playable slice now has a walking Visitor, doubled actors and smooth light. Replace the old glimpse and crawl brief, loose canvas options and quarter-brightness test with fixed silhouettes, one pixel scale and checks against both shaders. Use the [local review procedure](review-checklist.md) and [prompt pack](pixellab-prompts.md).

Numbers describing new art, thresholds and timings below are proposed production rules, including retained v1 choices. Current behaviour has source names alongside it. All pixel measurements are at native resolution.

## 1. What to see first

Relief Operator 9 can keep the line running by spending the light that keeps them safe. Draw a room where someone can tell which lamp they would run to next. Then take that lamp away.

* “Every gain is a wound.” Give the drill a fitted steel collar. Let the skin around it pucker along an uneven seam. Leave the cause underground.
* “Light is the border.” One warm accent family per scene, sodium-amber lamps against maroon-black dark. A failed lamp leaves a recognizable socket in the same place.
* “Hear it before you see it. Show effects, hide causes.” A long, close exhale, then a fold that stops moving when watched. Even a bright inspection frame must leave the viewer guessing what connects to it.
* “The factory is good on its own.” A player can trace cargo direction, find a jam and tell which port is empty with sound muted.
* “Precise machines, vague planet.” Give a machine a square seat and repeatable moving parts. Give the planet interrupted ridges that cross seams without repeating like masonry.

These are the five tests from [GDD v5](../gdd-v5.md) §§1–3 translated into drawing decisions. Follow §10’s “dread over jump scares” and “body horror through texture and sound, never gore”. In the Night 3 example, a hum stops and a lamp flickers before the line fails. Preserve the quiet interval. Never add a flash to announce a monster. Leave jokes to the Concern and its teletype.

## 2. Palette and value

Keep [palette.hex](palette.hex) unchanged. Each row is one swatch in [file order](palette.png). Count is the number of swatches in its band. Y is relative luminance computed in Python from linearized sRGB using the checklist function. Bands A through F start at Y = 0, .01, .05, .15, .30 and .50. These are drawing groups, independent of the sim’s light levels.

| Hex | ID | Band | Count | Y | Role |
|---|---|---|---:|---:|---|
| #120809 | void | A | 3 | 0.0032 | unseen field only |
| #0A0606 | ink | A | 3 | 0.0021 | contour and cuts |
| #1C0E10 | marrow | A | 3 | 0.0060 | deep skin |
| #2E1618 | flesh | B | 6 | 0.0122 | skin plane |
| #4A2426 | bruise | B | 6 | 0.0286 | fold |
| #7A584E | cartilage | C | 5 | 0.1167 | dry ridge |
| #5A1824 | vein | B | 6 | 0.0295 | wet seam |
| #8A2838 | pulse | C | 5 | 0.0721 | injury stitch or red signal |
| #C44858 | raw | D | 4 | 0.1708 | pulse speck |
| #2A2626 | rock_shadow | B | 6 | 0.0202 | stone recess |
| #4E4A4A | rock | C | 5 | 0.0701 | rock face |
| #7A7470 | rock_hi | D | 4 | 0.1780 | rock edge |
| #C4B49A | bone | E | 4 | 0.4671 | ceramic or dry glint |
| #6A3A28 | rust | C | 5 | 0.0624 | oxide and wire |
| #C8A040 | tallow | E | 4 | 0.3779 | fuel and process heat |
| #3A2A1C | scorched | B | 6 | 0.0264 | burnt soil |
| #2C2A28 | iron | B | 6 | 0.0234 | casing and deck |
| #5C5854 | steel | C | 5 | 0.0989 | raised plane |
| #8A8680 | steel_hi | D | 4 | 0.2401 | material rim |
| #E8A020 | sodium | E | 4 | 0.4240 | live lens or flame |
| #F0C860 | sodium_core | F | 2 | 0.6068 | source centre |
| #6E8A28 | ichor | D | 4 | 0.2165 | only green, wet sign or fixed signal |
| #A8B05A | lime | E | 4 | 0.4011 | kiln cargo, yellow mineral |
| #E8B448 | teletype | F | 2 | 0.5027 | HUD amber only |

Use A–B for gaps and ground, C for relief, D for an edge, E–F for signs. Adjacent bands can touch inside a material. At an identifying edge separate by at least two bands, e.g. D over B. Put a pixel of ink between independent bright shapes (D–F). Never rely on light against light. A lens and its core are one shape.

Use iron → steel → steel_hi for steel, marrow → flesh → bruise for skin, vein → pulse → raw for wet detail. Keep rust and tallow as material colours. Reserve sodium for light sources, at most 8 sodium pixels plus 2 sodium_core per source per frame. Allow at most 2 raw pixels per tile. Keep the relay’s signal inside its indicator. Never substitute lime for ichor. Colour caps below count distinct visible colours per frame including ink. Keep the same ramp across a clip.

## 3. Scale, pose and sorting

Use Factorio-style 3/4 on the square 32 px grid (GDD §§10, 11.1, 15.2). North is up. Show the top and south face together, roughly the digest’s low top-down view. Flat ground fills a square. No diamonds. One source pixel (texel) per world pixel, nearest filtering, no resolution variants, no pre-enlargement. Use full untrimmed PNGs, binary alpha and 16 px canvas increments. Keep flat world tiles on 32 px increments.

**Transition only.** In `SlicePresentation.swift` and `DarkSliceScene.swift`, actorScale 2.0 makes the current 32×64 and 64×80 canvases occupy 64×128 and 128×160 scene points. A later code job **must set actorScale to 1.0** with the new 32×48 and 32×64 art. Those will occupy 32×48 and 32×64 points before zoom. Lamps and tiles stay at native density.

At the requested 0.8 preview, 32 pt × 0.8 = 25.6 pt per tile. Each texel averages 0.8 pt or 2.4 physical pixels at 3×. Inspect thin rails for uneven sampling. This checkout’s `data/ui.json` specifies 0.75 day and 1.0 night, look-ahead 0.35 cone radius. The dark scene sets no camera zoom and uses a clamped 3-tile lead in SlicePresentation. Check all three scales.

For free-standing sprites place the base at bottom centre (0.5, 0), planted row at height minus one. Keep overhang north only. The slice places actors at their position and lamps at tile centres. Sort by foot, northern first, stable input order on ties. Use the same order for the alpha mask. For future multi-cell buildings sort at the south edge of the occupied cells. Station layers remain below actors and inside their cells.

## 4. Darkness is part of the drawing

Read the silhouette as soon as the foot crosses into light. The head never gets a second chance to light itself. Check the shape first on void, then on deck and flesh. Keep the suit’s shoulder break, the Visitor’s open gap and the lamp’s bracket readable without their bright details.

**Simulation.** `data/ui.json`, `data/buildings.json`, MarrowSim’s VisionField and DarkSlice give Lit ≥0.5, Dim ≥0.15 below Lit, otherwise Dark. Perception reaches 12, 6 and 1.5 tiles respectively with line of sight. The cone can reveal beyond perception. Day/night half angles are 35°/30°, radii 10/6, soft edge 0.6 tiles. The slice uses night cone settings for sprite visibility. Lamp strength holds at 1 through 3 tiles then falls linearly to 0.4 at 4, zero beyond. The sim takes the maximum with ambient on open ground.

**Presentation.** `Render/VisionLighting.swift` and `VisionLightingShader.swift` add up to six nearest lamps with soft shadows, tint (1,.78,.52), torch (1,.93,.8), ambient and a neutral near light peaking at .13. Lamp/torch attenuation is (1 − smoothstep(.45r,r,d)) / (1 + .055d²), for distance d and radius r (torch includes soft edge). Thus even a sim Dim lamp at exactly radius contributes zero there. Range, occlusion and the foot fade modulate the result. Test a moving cone too. One scalar cannot predict every pixel.

Use these reproducible neutral proxies from the shader, omitting grain and flicker. For RGB c, hidden base h = .2 × void. Visible output = h + (c − h) × f. Memory adds .055 × (.1c + .9 grey) to h at full recall, grey = .299R + .587G + .114B. Use the same transform on the void test tile. Python results below give steel_hi luminance and contrast against that tile.

| Test | Factor and reason | Y | Ratio |
|---|---|---:|---:|
| Lit | 1.0 clamp ceiling | .24012 | 5.45134 |
| Dim | .40 sim edge reference | .03822 | 1.70931 |
| Dark, just visible | .13 near light peak | .00664 | 1.11187 |
| Memory | .055, 90% grey | .00287 | 1.04061 |

These stress tests compare material choices. They do not guarantee recognition at zero light. With hidden feet, all masked pixels settle to h, including the lens. Smooth memory applies to terrain only. Actor memory previews are diagnostic. The older `VisionShader.swift` instead mixes propagated light toward at least .85 in the cone, blends by reveal, and uses .35 brightness with .7 desaturation for memory (the UI settings). See [smooth lighting](../smooth-lighting.md) for the 10 Hz gate and 75 ms fade time constant.

| Class | Read in Dim |
|---|---|
| Player | Break iron torso with steel_hi shoulder yoke and a bone cuff below the helmet. |
| Visitor | An interrupted steel_hi wet ridge down one flank, a single low bone glint and open space between folds. |
| Lamp | Keep a steel_hi cage and broad base even with no lens light. |
| Machine | Carry steel_hi around the raised lip inside ink. Separate the output with a dark notch. |
| Belt | Pair pale rails around an iron lane. Leave room for cargo. |
| Floor | Keep the field A–B with sparse C wear. Leave the brighter edge to occupants. |
| Wall | Continuous raised D cap above a recessed B face. Keep the walking side clear. |

## 5. Pixel construction

* Actors, lamps, relay, production machines, belts and splitter get a 1 px ink (#0A0606) contour on at least 90% of the four-neighbour boundary. Break it only at ports or taper tips. One interior ink cut may separate touching limbs.
* Station walls and fixtures use selective 1 px ink at exposed changes of plane. Ground has no outline around a cell. Allow 1 px cuts at material boundaries only.
* Use three self-shading steps per solid material (dark, body, edge), top-left high and bottom-right recessed in screen space, even when facing west. Two flat values per ground material, no directional floor shading. Cluster texture in runs of 2–4 pixels. Isolated pixels are reserved for the listed accents.
* No dithering, gradients, soft alpha, cast shadows, ground occlusion, baked light, glow, beam, ambient tint or painted memory. Self-shade inside the object only. The shader owns the rest.

## 6. Asset contracts

All directions below are authored views. Four means S/E/N/W. Eight adds SE/NE/NW/SW later for actors. Single means one fixed orientation. Stills use one frame at 0 fps unless a playback rate is specified. Counts are per direction. Use the bottom-centre anchor in §3 except station and terrain art, which registers at the top-left of its map cell.

### Operator and Visitor · GDD §§1, 8.6, 8.10, 10

**Player** · Locate the operator and read their gait. 32×48 (1½ tiles high), 1×1 footprint. Standing silhouette 44–48 px high, at most 26 wide to clear the aim cone. Helmet 12 px tall, about 1:4 of total height. Keep a shoulder notch and separate boots. Four now, eight target. Cap 8 from ink, iron, steel, steel_hi, bone, rust, marrow, pulse.

Fine uses idle 4 at 2 fps and walk 4 at 10 fps, as in DarkSliceScene. Proposed Hurt drops one shoulder and Bleeding adds a pulse-coloured torn seam and deeper lean. Both use 4 idle at 2 and 4 limp at 6 fps. Down uses a tucked prone single view, 2 at 2 fps, same canvas, grounded pack instead of boots, standing height waived. Keep vignette, heartbeat and limp as health cues. No bar or blood spray.

**Visitor** · Mark the advancing edge of danger. 32×64 (2 tiles high), 1×1 footprint, silhouette 60–64 px high, at most 24 wide. Target 64:48 or 4:3 of the player’s height. No head at any ratio. Four now, eight target. Cap 6 from ink, marrow, bruise, cartilage, steel_hi, bone. Use steel_hi as a wet value, never metal armour.

The actor walks, but the image is only the part intersecting the room. End the upper fold in separated tapered strips, leave a gap through the middle and let one long contact drag below it. Never close a head, chest and paired legs into a complete body. **No face, skull, eyes, teeth or gore**, including in negative space. “Has teeth” in §8.6 describes consequences. A visible skull defeats the encounter even in a single frozen frame.

| Concept | Drawing test | Decision |
|---|---|---|
| A · Hanging fold | One long hooked edge pulls a shorter trailing strip. The gap stays open to one side. | Recommend. A single hook reads at rest and cannot be mistaken for the helmet. |
| B · Split curtain | Two unequal vertical folds part around an off-centre slit, dragging a loose hem. | Sample alongside A. Watch for paired feet or eye-like holes. |
| C · Crooked reach | One jointed length returns on itself above a low wet mass. | Reserve. The bend risks reading as a broken lamp. |

Creep 4 at 6 fps, idle 1 at nominal 2 fps. Watched holds the current frame at 0 fps, no pose swap. Unwatched it approaches a reachable dim/dark light edge and snuffs from there. Lit ground banishes it. Never draw it standing in the lamp centre to attack. Lead with the long close exhale. If already visible and moving, let one low glint slide 1 px along the fold during the exhale. No breath cloud or mouth. Stop even that glint when watched. The separate cone-tip glimpse uses 2 fragment frames (`data/events.json`), never a full reveal. Use the Visitor canvas with the height minimum waived, proposed 6 fps once. Spawn the actor on Dark ground outside the HUD. If adjacent on Dim or Dark, the operator goes Down. A flare banishes and a fuelled Burner Ring repels. Show the result through the operator or lamp, never an attack close-up.

### Lamp and relay · GDD §§8.2–8.7, 10

Both single, 32×48, 1×1, maximum width 28. Lamp shows safety and repair. Use a rectangular bolted cage, two uprights and a broad socket. Cap 8 from ink, iron, steel, steel_hi, bone, rust, sodium, sodium_core. Lit and alternate flicker differ by 1 core pixel (2 at 2 fps proposed). Snuffed has intact dead glass. Severed has a split cage and exposed lead on the same seat. Both dark stills must read without amber. The scene selects snuffed within severed, distinct from a manual Off in the GDD.

Cascade warning uses the existing tick pulse (alpha .3/1, two ticks each at 20 Hz) for the last 1 s of a 30 s interval. Keep source PNG alpha binary. The minor Flicker event uses 3 flickers over 2 s. See `data/events.json` lampCascade and flicker. Never bake a dim pool.

Relay beacon proposal for repair feedback, cap 7 from ink, iron, steel, steel_hi, bone, pulse, ichor. Broken has an open contact and red pulse blink (2 at 2 fps). Fixed bridges the gap with a steady green ichor indicator (1 still). Signal pixels only, no spill. This is a requested study. The GDD and buildings data do not define a broken beacon state for the light priority relay.

### Production · GDD §§7, 8.2, 8.7, 10

Footprints and speeds come from `data/buildings.json`. All use four views, including burner ports. Machine cap 8 from ink, iron, steel, steel_hi, bone, rust, tallow, sodium, sodium_core (choose at most 8). Belt and splitter cap 6 from ink, iron, steel, steel_hi, bone, rust.

| Asset and purpose | Canvas / tiles | Working frames at fps | Distinguishing part |
|---|---|---|---|
| Drill extracts ore | 64×64 / 2×2 | 8 at 12, 3 fps without power (×.25) | reciprocating collar, output chute |
| Smelter makes plate | 64×64 / 2×2 | 4 at 8 | square throat and plate lip |
| Kiln makes lime | 64×64 / 2×2 | 4 at 8 | round drum and vent |
| Assembler makes parts | 64×64 / 2×2 | 4 at 8 | opposed jaws |
| Tallow burner supplies power | 64×64 / 2×2 | 4 at 8 | fuel cup and contained flame |
| Straight belt moves cargo | 32×32 / 1×1 | 8 at 16 | transverse cleats advance 4 px per frame |
| Corner turns cargo | 32×32 / 1×1 | 8 at 16 | bent rails, cleats follow the turn |
| Splitter distributes cargo | 32×32 / 1×1 | 4 at 8 | moving fork |

Each applicable nonworking state is a still. Idle parks the part, Starved shows an open empty inlet, Blocked closes the output gate. Held stops movement, with status supplied by telemetry. Use only states the sim reports. An empty burner loses its flame. An empty moving belt still runs. A jam shows stopped cargo separately. Never paint cargo into the lane. Leave room for two 16×16 items per tile. One belt cycle travels 32 px at 2 tiles/s. Keep process heat inside the throat.

### Station and terrain · GDD §§8.3, 10, 11.1, 12.4

Single static 32×32 cells, 1×1. Station structure is opaque, fixture overlays may be transparent. No overhang, flips or runtime rotations. Keep the 256×96 atlas, 8 columns, row-major with 5 unused cells. The table groups exact local IDs from `Art/station/station.tsx`. Preserve names, ground and blocked values.

| IDs and names | ground | blocked | purpose |
|---|---|---|---|
| 0 deck, 1 grate, 2 hazard | plating | false | walking lane, drain, threshold |
| 3 bulkhead, 4 wall-face, 5 wall-pipes | wall | true | room edge and service wall |
| 6 organic, 7 hold-pit | hold | false | skin breach and walkable danger |
| 8 locker, 9 workbench, 10 machine, 11 pipes, 12 crate | wall | true | blocked station fixtures |
| 13 debris, 14 open-door | plating | false | scraps and fixed open passage |
| 15 hab-sign, 16 solid-shell, 17 door-jamb | wall | true | Hab marker, outer fill, doorway sides |
| 18 floor-litter | plating | false | small walkable scraps |

Station floor cap 5, wall and fixture cap 6. Choose from ink, iron, steel, steel_hi, rust, bone, with steel_hi and bone reserved for walls and fixtures. Use rust hatching on thresholds. Keep solid-shell a quiet fill. Use terrain colours on hold. Preserve Structure, Fixtures and hidden Simulation as in [Tiled station](../tiled-station.md). The old generator overwrites sheet and preview. Retire or update it before replacing art. Run `python3 scripts/export_station.py --check` after packing.

Exterior terrain cap 5 per tile. Flesh and hold use ink, marrow, flesh, bruise, vein, cartilage. Join uneven folds across edges. Cartilage marks dry Ribs with short broken arcs. Rock uses ink, rock_shadow, rock, rock_hi, iron. Plating follows station floor. Check repeats in a 3×3 patch. For future mixed terrain keep v1’s 16 edge combinations (N/E/S/W bits 1/2/4/8), manually verify joins. Station IDs are independent.

## 7. Desk checks

| Do | Don’t |
|---|---|
| Approve one south operator first. | Start unrelated generations without a shared style image. |
| Compare native pixels side by side. | Double actor texels over native floor pixels. |
| Put a cuff below the helmet. | Concentrate the whole player read in a bright head over an ink torso. |
| Cut an open gap through the Visitor. | Allow a skull dome, socket pair or profile jaw. |
| Leave one dragging contact. | Repeat the operator’s head, arms and trouser legs on the threat. |
| Freeze any creep frame for inspection. | Hide a complete body behind speed or darkness. |
| Bolt the lamp to a wide socket. | Put a lantern on one thin stick. |
| Split the cage in place. | Widen the severed canvas to fit a bent pole. |
| Use an iron field and recessed joins. | Fill almost all plating with steel. |
| Run a fold across a tile boundary. | Divide flesh into rectangular brick courses. |
| Draw each port facing anew. | Rotate the south face onto the side. |
| Reserve sodium for working sources. | Paint hazard stripes in lamp colours. |
| Register every planted row. | Trim frames independently or add shadow padding. |
| Test one foot crossing a cone edge. | Brighten a head from the tile behind it. |

## 8. Later code and open decisions

1. Switch scale and both actor canvases together. Normalize all lamp states to 32×48. Recheck mask, sort and camera margins.
2. Keep the current loader contract `<prefix>_<clip>_<facing>_<NN>.png`, starting at 00 without gaps. `Render/PlaceholderArt.swift` stops on the first missing index. Extend Facing and input selection for eight views later.
3. Wire health clips, lit/flicker alternates and approved signals. Keep current lamp_lit, lamp_snuffed and lamp_severed stems. Never add pre-lit actor variants.
4. Turn the checklist into a repository palette and alignment checker. Pack untrimmed nearest atlases by terrain, buildings, belts, actors, items and effects. Keep the Tiled sheet separate.
5. Retain v1 Suture direction for the HUD. Use bone hide, dark stitches and bone knobs. Progress from dry to stained, torn, blistered and swollen over nights 1–5. Keep numbers steady, each symbol beside a number, growth behind controls, 56 pt hit rectangles and labels at least 11 pt per `data/ui.json`. Tile edge bands, preserve corners and never stretch panel interiors. The world pack does not replace UI, growth, item or wider MVP commissioning lists. Preserve the old inventory in git history as planning material.

Open for Phill are the scale and four-view transition, A versus B, retaining the palette, Pro budget, and whether to commission the beacon. Reconcile GDD §12.4 with the smooth composite and confirm camera zoom before final device approval.
