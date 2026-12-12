# Devvo’s run sheet

Use the ordered [JSON](pixellab-prompts.json) for inputs, the [bible](style-bible.md) for construction and playback, and the [checklist](review-checklist.md) for pass/fail. Descriptions below can be pasted verbatim with the matching JSON settings. This is a plan. No connector calls have been made.

## 0 · Prepare locally

Use [palette.png](palette.png) as the colour reference. It is a 6 by 4 grid of 16 px squares in palette.hex order, made locally with Pillow. To reproduce it from the repository root, run the following in Python.

```python
from pathlib import Path
from PIL import Image
root = Path("docs/art")
colors = [tuple(bytes.fromhex(s[1:7])) for s in
          (root/"palette.hex").read_text().splitlines() if s and not s.startswith("# ")]
assert len(set(colors)) == 24
im = Image.new("RGB", (6, 4))
im.putdata(colors)
im.resize((96, 64), Image.Resampling.NEAREST).save(root/"palette.png")
```

## Approval order

1. **Player alone.** Generate step 1 and stop. A south still tests helmet, metal, cloth, ink weight and scale without contaminating the reference with floor, light or a second subject. Phill chooses one cleaned 32×48 PNG. Save that immutable image as `$player`. Replacing it restarts review of dependants.
2. **Five groups including that player.** Steps 2–7 add two Visitor options, one three-state lamp strip, deck plus bulkhead and a drill. Review the two station cells together under the same feet. Choose a Visitor by pausing on each silhouette. The drill tool supplies eight views, keep four cardinals. Stop for Phill’s group approval. Bind `$choice` to the approved south fold or curtain. Both trials must be reviewed, only the winner travels forward.
3. **Factory, room, surface.** Approve 8–14 together, 15–30 together and 31–35 together. Step 30 is optional. Use 5–6, 15–29 and 31–32 to pack the 19 TSX slots by **local tile ID**, never by step order. Validate on the existing room. Use deck for station plating.
4. **Motion.** Approve 36–37 before clips 38–47, then 48–62. Each row advances time unless the description names states. Reassemble the two drill halves before judging the loop. Restore the approved south still wherever it is the key pose. Use the bible’s frame rates and filename contract. Freeze the actual watched pose. Reuse the flicker pair for warning events. Phill reviews each group before release to integration.

## Running a step

* Resolve `depends_on` in ascending order. Pass only `tool` and its `params` to the connector. Strings beginning with a dollar sign are local bindings. Replace them with the actual base64 PNG bytes before submission. Keep the original player as `style_image_base64` on **every** later call. The palette swatch supplies colours only.
* For `reference_images`, substitute the approved cleaned subject from the named step. Use a single state strip for lamp, a horizontal S/E/N/W strip for directional subjects, and the complete first half for drill-return. Never substitute that subject for the style image. Keep reference sheets within 256×256. Check the encoded PNG survived transport. The digest warns of truncated long base64 inputs.
* Save the asynchronous ID and poll the matching getter described by the connector. Do not resubmit while waiting. One Pro image call returns a candidate set. Pick one complete layout, never mix poses from unrelated candidates. Sheet layout is a drawing request. Reject misplaced cells or fix by whole-pixel registration. If a strip cannot be recovered, repeat the same Pro request one cell at a time with its cell dimensions and subject, anchor and palette intact. Count every retry separately.
* Use the post list locally in order. Strip transparent padding only. Never shrink an oversized drawing or cut off feet. Repair shape and binary alpha before colour reduction. **Quantize every output**, including Pro and directional objects. Sample swatch centres at (8 + 16x, 8 + 16y), intersect with the step palette, and map each visible RGB to the closest allowed swatch by sum of squared channel differences, ties in file order. Use one fixed mapping across all facing and animation cells, no dithering. Preserve transparent pixels. Check the class cap again. If using the connector instead, `reduce_colors` takes same-size `images_base64` together with `palette_image_base64` from the swatch and `dithering` set to `none`. Recheck subsets locally. That optional call has no quoted price here.
* One native pixel per texel throughout. The sheet approach keeps the player reference explicit on every generation. Dedicated animation calls in the digest lack that style input and a quoted price. All exclusions belong in the description. No extra control fields.

## Generation budget

Phill confirmed Tier 1 Pixel Apprentice on 11 December 2026, 2,000 generations/month, images up to 320×320, Pro edits up to 256×256, Pro, animation and map tools available. This pack uses no TIER? operations. If access changes, keep the last approved references and finish manually or pause. Do not silently change projection or lose the anchor.

The 11 December connector digest quotes 10/15/25 generations per `create_image_pro` candidate set without giving exact bands. Use the outer bounds. A `create_8_direction_object` up to 84 px costs 10. These totals assume one call per JSON step and local cleanup.

| Scope | Pro sets | Directional calls | Generations | Monthly share |
|---|---:|---:|---:|---:|
| Anchor only | 1 | 0 | 10–25 | 0.5–1.25% |
| Five-group sample including anchor and both Visitors | 6 | 1 | 70–160 | 3.5–8% |
| Entire pack including sample and beacon | 54 | 8 | 620–1,430 | 31–71.5% |

At the upper estimate that leaves 570 generations from a fresh allowance before retries. This covers the world assets and clips listed here. It excludes later diagonal actors, optional connector cleanup and unrelated MVP work. No live balance or exact Pro price checked. Record actual spend after each call and compare with remaining allowance before reruns.

## Copy-ready descriptions
### 1 · player · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x48 px. One south-facing Relief Operator 9, standing 46 px high, at most 26 px wide. Sealed station suit, asymmetric shoulder yoke, distinct boots and compact torch without a beam. Palette of ink, iron, steel, steel_hi, bone, rust, marrow, pulse. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Keep a 12 px helmet, shoulder break and bone cuff. No health bar. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 2 · fold · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x64 px. South-facing Visitor fragment, 60–64 px tall, maximum width 24 px. One tall hanging hook pulls a shorter tapered strip. Leave a gap open on the right and drag one contact. A broken wet ridge carries the silhouette. Avoid human anatomy. Palette of ink, marrow, bruise, cartilage, steel_hi, bone. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. No face, no skull, no eyes, no teeth, no gore, no head or complete body. One low bone glint, never paired. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 3 · curtain · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x64 px. South-facing Visitor fragment, 60–64 px tall, maximum width 24 px. Unequal hanging folds open around an off-centre slit with a trailing hem. No paired legs. A broken wet ridge carries the silhouette. Avoid human anatomy. Palette of ink, marrow, bruise, cartilage, steel_hi, bone. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. No face, no skull, no eyes, no teeth, no gore, no head or complete body. One low bone glint, never paired. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 4 · lamp · create_image_pro

Low top-down 3/4 pixel art on a square grid, 96x48 px, 3 columns by 1 row of 32x48 px cells, zero gutter, read across then down. Same bolted station lamp in three states left to right. Twin posts, broad socket, rectangular cage, width at most 28 px. Lit with amber glass, snuffed with intact dark glass, severed with split cage and loose lead. No pole lantern or light on dead states. Palette of ink, iron, steel, steel_hi, bone, rust, sodium, sodium_core. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Sodium only in live lens, at most 8 amber and 2 core pixels. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 5 · deck · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 0 deck. Walkable iron plates, sparse steel abrasion and recessed staggered joins. Match opposite edges. Avoid bright fields. Palette of ink, iron, steel, rust. Flat ground, two values per material, 1 px ink only at type boundaries, no boxed seams. Fill the cell. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 6 · bulkhead · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 3 bulkhead. Blocked raised steel cap across full width and recessed iron front. No opening or side spill. Palette of ink, iron, steel, steel_hi, rust, bone. Selective 1 px ink at changes of plane. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Fill the cell. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 7 · drill · create_8_direction_object

Low top-down 3/4 pixel art on a square grid, 64x64 px. Idle two-tile mining drill with raised collar, parked piston and notched output chute. Show ports in each direction, keep south face visible and upright. No ore or flame. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 8 · smelter · create_8_direction_object

Low top-down 3/4 pixel art on a square grid, 64x64 px. Idle smelter with square throat and plate lip, raised collar and clear ports. Keep the south face upright in each view. No cargo or live heat. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 9 · kiln · create_8_direction_object

Low top-down 3/4 pixel art on a square grid, 64x64 px. Idle kiln with round drum and vent, raised collar and clear ports. Keep the south face upright in each view. No cargo or live heat. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 10 · assembler · create_8_direction_object

Low top-down 3/4 pixel art on a square grid, 64x64 px. Idle assembler with opposed jaws and output slot, raised collar and clear ports. Keep the south face upright in each view. No cargo or live heat. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 11 · burner · create_8_direction_object

Low top-down 3/4 pixel art on a square grid, 64x64 px. Idle burner with tallow fuel cup and exhaust, raised collar and clear ports. Keep the south face upright in each view. No cargo or live heat. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 12 · straight · create_8_direction_object

Low top-down 3/4 pixel art on a square grid, 32x32 px. Parked straight belt with parallel rails. Iron lane, cleats, pale rails, open ports to cell edge. Keep cargo separate. No arrows. Palette of ink, iron, steel, steel_hi, bone, rust. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 13 · corner · create_8_direction_object

Low top-down 3/4 pixel art on a square grid, 32x32 px. Parked quarter-turn corner belt with bent rails. Iron lane, cleats, pale rails, open ports to cell edge. Keep cargo separate. No arrows. Palette of ink, iron, steel, steel_hi, bone, rust. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 14 · splitter · create_8_direction_object

Low top-down 3/4 pixel art on a square grid, 32x32 px. Parked splitter with moving fork and distinct outlets. Iron lane, cleats, pale rails, open ports to cell edge. Keep cargo separate. No arrows. Palette of ink, iron, steel, steel_hi, bone, rust. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 15 · grate · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 1 grate, walkable inset drain with interrupted slats. Stay inside one cell. Avoid luminous markings. Palette of ink, iron, steel, rust. Flat ground, two values per material, 1 px ink only at type boundaries, no boxed seams. Fill the cell. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 16 · hazard · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 2 hazard, walkable threshold with dull rust hatching. Stay inside one cell. Avoid luminous markings. Palette of ink, iron, steel, rust. Flat ground, two values per material, 1 px ink only at type boundaries, no boxed seams. Fill the cell. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 17 · wall-face · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 4 wall-face, solid recessed front panel. Stay inside one cell. Avoid luminous markings. Palette of ink, iron, steel, steel_hi, rust, bone. Selective 1 px ink at changes of plane. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Fill the cell. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 18 · wall-pipes · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 5 wall-pipes, blocked front with vertical supply pipes. Stay inside one cell. Avoid luminous markings. Palette of ink, iron, steel, steel_hi, rust, bone. Selective 1 px ink at changes of plane. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Fill the cell. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 19 · locker · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 8 locker, paired closed steel doors. Stay inside one cell. Avoid luminous markings. Palette of ink, iron, steel, steel_hi, rust, bone. Selective 1 px ink at changes of plane. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Fill the cell. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 20 · workbench · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 9 workbench, inset bench and tool recess. Stay inside one cell. Avoid luminous markings. Palette of ink, iron, steel, steel_hi, rust, bone. Selective 1 px ink at changes of plane. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 21 · machine · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 10 machine, stationary control cabinet with dark vents. Stay inside one cell. Avoid luminous markings. Palette of ink, iron, steel, steel_hi, rust, bone. Selective 1 px ink at changes of plane. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 22 · pipes · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 11 pipes, two horizontal pipes joining at both edges. Stay inside one cell. Avoid luminous markings. Palette of ink, iron, steel, steel_hi, rust, bone. Selective 1 px ink at changes of plane. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 23 · crate · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 12 crate, sealed cross-braced bin. Stay inside one cell. Avoid luminous markings. Palette of ink, iron, steel, steel_hi, rust, bone. Selective 1 px ink at changes of plane. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 24 · debris · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 13 debris, low walkable scraps. Stay inside one cell. Avoid luminous markings. Palette of ink, iron, steel, rust. Flat ground, two values per material, 1 px ink only at type boundaries, no boxed seams. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 25 · open-door · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 14 open-door, fixed walkable sill open across the middle. Stay inside one cell. Avoid luminous markings. Palette of ink, iron, steel, rust. Flat ground, two values per material, 1 px ink only at type boundaries, no boxed seams. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 26 · hab-sign · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 15 hab-sign, bone shelter pictogram without letters. Stay inside one cell. Avoid luminous markings. Palette of ink, iron, steel, steel_hi, rust, bone. Selective 1 px ink at changes of plane. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 27 · solid-shell · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 16 solid-shell, solid dark ink fill without detail. Stay inside one cell. Avoid luminous markings. Palette of station ink only. Flat unshaded ink, no outline, no highlights. Fill the cell. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 28 · door-jamb · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 17 door-jamb, blocked upright with rust safety edge. Stay inside one cell. Avoid luminous markings. Palette of ink, iron, steel, steel_hi, rust, bone. Selective 1 px ink at changes of plane. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Fill the cell. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 29 · floor-litter · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 18 floor-litter, short walkable loose wire off centre. Stay inside one cell. Avoid luminous markings. Palette of ink, iron, steel, rust. Flat ground, two values per material, 1 px ink only at type boundaries, no boxed seams. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 30 · relay · create_image_pro

Low top-down 3/4 pixel art on a square grid, 96x48 px, 3 columns by 1 row of 32x48 px cells, zero gutter, read across then down. Same squat repair beacon at most 28 px wide. Left broken open contact with red pulse indicator, middle same broken contact blink off, right bridged contact fixed steady ichor green. Keep red and green inside the indicator. Palette of ink, iron, steel, steel_hi, bone, pulse, ichor. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 31 · organic · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 6 walkable organic breach, a puckered skin seam. Match opposite edges. No brick courses or gore. Palette of ink, marrow, flesh, bruise, cartilage. Flat ground, two values per material, 1 px ink only at type boundaries, no boxed seams. Fill the cell. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 32 · hold-pit · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Station 7 walkable hold pit, a low marrow hollow without a raised rim. Match opposite edges. No brick courses or gore. Palette of ink, marrow, flesh, bruise, cartilage. Flat ground, two values per material, 1 px ink only at type boundaries, no boxed seams. Fill the cell. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 33 · flesh · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Flesh field, irregular skin folds running through the edges. Match opposite edges. No brick courses or gore. Palette of ink, marrow, flesh, bruise, cartilage. Flat ground, two values per material, 1 px ink only at type boundaries, no boxed seams. Fill the cell. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 34 · cartilage · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Dry cartilage over skin, broken tapering arcs. Match opposite edges. No brick courses or gore. Palette of ink, marrow, flesh, bruise, cartilage. Flat ground, two values per material, 1 px ink only at type boundaries, no boxed seams. Fill the cell. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 35 · rock · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x32 px. Rock with angular fractures and uneven clusters. Match opposite edges. No brick courses or gore. Palette of ink, rock_shadow, rock, rock_hi, iron. Flat ground, two values per material, 1 px ink only at type boundaries, no boxed seams. Fill the cell. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 36 · player-views · create_image_pro

Low top-down 3/4 pixel art on a square grid, 128x48 px, 4 columns by 1 row of 32x48 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Standing operator, preserve south view, 44–48 px high and at most 26 wide. No mirrored fittings. Palette of ink, iron, steel, steel_hi, bone, rust, marrow, pulse. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Keep a 12 px helmet, shoulder break and bone cuff. No health bar. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 37 · visitor-views · create_image_pro

Low top-down 3/4 pixel art on a square grid, 128x64 px, 4 columns by 1 row of 32x64 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Use only the selected Visitor fragment. Open gap, one dragging end, wet ridge. Keep height 60–64 px, width at most 24 px. No paired legs. Palette of ink, marrow, bruise, cartilage, steel_hi, bone. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. No face, no skull, no eyes, no teeth, no gore, no head or complete body. One low bone glint, never paired. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 38 · idle · create_image_pro

Low top-down 3/4 pixel art on a square grid, 128x192 px, 4 columns by 4 rows of 32x48 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Fine, breathe through a slow rise and settle of the shoulder yoke. Rows are successive loop phases. Hold height 44–48 px and width within 26 px. No blood or repeated end frame. Palette of ink, iron, steel, steel_hi, bone, rust, marrow, pulse. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Keep a 12 px helmet, shoulder break and bone cuff. No health bar. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 39 · walk · create_image_pro

Low top-down 3/4 pixel art on a square grid, 128x192 px, 4 columns by 4 rows of 32x48 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Fine, walk with alternating planted boots. Rows are successive loop phases. Hold height 44–48 px and width within 26 px. No blood or repeated end frame. Palette of ink, iron, steel, steel_hi, bone, rust, marrow, pulse. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Keep a 12 px helmet, shoulder break and bone cuff. No health bar. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 40 · hurt-idle · create_image_pro

Low top-down 3/4 pixel art on a square grid, 128x192 px, 4 columns by 4 rows of 32x48 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Hurt, one lowered shoulder, shallow breathing. Rows are successive loop phases. Hold height 44–48 px and width within 26 px. No blood or repeated end frame. Palette of ink, iron, steel, steel_hi, bone, rust, marrow, pulse. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Keep a 12 px helmet, shoulder break and bone cuff. No health bar. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 41 · hurt-limp · create_image_pro

Low top-down 3/4 pixel art on a square grid, 128x192 px, 4 columns by 4 rows of 32x48 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Hurt, unequal weight transfer, one lowered shoulder. Rows are successive loop phases. Hold height 44–48 px and width within 26 px. No blood or repeated end frame. Palette of ink, iron, steel, steel_hi, bone, rust, marrow, pulse. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Keep a 12 px helmet, shoulder break and bone cuff. No health bar. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 42 · bleeding-idle · create_image_pro

Low top-down 3/4 pixel art on a square grid, 128x192 px, 4 columns by 4 rows of 32x48 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Bleeding, deeper lean and pulse-coloured torn seam, laboured breath. Rows are successive loop phases. Hold height 44–48 px and width within 26 px. No blood or repeated end frame. Palette of ink, iron, steel, steel_hi, bone, rust, marrow, pulse. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Keep a 12 px helmet, shoulder break and bone cuff. No health bar. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 43 · bleeding-limp · create_image_pro

Low top-down 3/4 pixel art on a square grid, 128x192 px, 4 columns by 4 rows of 32x48 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Bleeding, pulse-coloured torn seam, drag one boot with a deep lean. Rows are successive loop phases. Hold height 44–48 px and width within 26 px. No blood or repeated end frame. Palette of ink, iron, steel, steel_hi, bone, rust, marrow, pulse. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Keep a 12 px helmet, shoulder break and bone cuff. No health bar. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 44 · down · create_image_pro

Low top-down 3/4 pixel art on a square grid, 64x48 px, 2 columns by 1 row of 32x48 px cells, zero gutter, read across then down. Down operator tucked prone, pack grounded, two successive breathing poses within 26 px width. No wounds or standing figure. Palette of ink, iron, steel, steel_hi, bone, rust, marrow, pulse. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Keep a 12 px helmet, shoulder break and bone cuff. No health bar. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 45 · creep · create_image_pro

Low top-down 3/4 pixel art on a square grid, 128x256 px, 4 columns by 4 rows of 32x64 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Four successive loop rows. Drag, coil, pull, release. Keep selected open silhouette 60–64 px high and at most 24 wide. Slide a low glint one pixel during exhale. No walking humanoid or breath cloud. Palette of ink, marrow, bruise, cartilage, steel_hi, bone. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. No face, no skull, no eyes, no teeth, no gore, no head or complete body. One low bone glint, never paired. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 46 · glimpse · create_image_pro

Low top-down 3/4 pixel art on a square grid, 64x64 px, 2 columns by 1 row of 32x64 px cells, zero gutter, read across then down. Two cone-tip glimpses left to right, height minimum waived, only a short portion of the selected dragging edge shifting on contact. No cone or complete silhouette. Palette of ink, marrow, bruise, cartilage, steel_hi, bone. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. No face, no skull, no eyes, no teeth, no gore, no head or complete body. One low bone glint, never paired. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 47 · flicker · create_image_pro

Low top-down 3/4 pixel art on a square grid, 32x48 px. Repeat only the first live cage from the reference, shift one hot core pixel. No geometry change, no split lead. Palette of ink, iron, steel, steel_hi, bone, rust, sodium, sodium_core. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Sodium only in live lens, at most 8 amber and 2 core pixels. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 48 · drill-stops · create_image_pro

Low top-down 3/4 pixel art on a square grid, 256x128 px, 4 columns by 2 rows of 64x64 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. drill status studies. First row starved with empty open inlet, second row blocked with shut output. No motion, flame or cargo. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 49 · drill-work · create_image_pro

Low top-down 3/4 pixel art on a square grid, 256x256 px, 4 columns by 4 rows of 64x64 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Working drill, piston descends and collar turns. Rows advance through first half of eight phases. Keep ports fixed. No duplicated endpoint or painted cargo. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 50 · drill-return · create_image_pro

Low top-down 3/4 pixel art on a square grid, 256x256 px, 4 columns by 4 rows of 64x64 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Working drill phases five through eight, piston retracts as collar completes rotation. Join back to first descent without repeated pose. No port drift. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 51 · smelter-stops · create_image_pro

Low top-down 3/4 pixel art on a square grid, 256x128 px, 4 columns by 2 rows of 64x64 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. smelter status studies. First row starved with empty open inlet, second row blocked with shut output. No motion, flame or cargo. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 52 · smelter-work · create_image_pro

Low top-down 3/4 pixel art on a square grid, 256x256 px, 4 columns by 4 rows of 64x64 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Working smelter, plate lip reciprocates in square throat. Rows advance through one continuous loop. Keep ports fixed. No duplicated endpoint or painted cargo. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 53 · kiln-stops · create_image_pro

Low top-down 3/4 pixel art on a square grid, 256x128 px, 4 columns by 2 rows of 64x64 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. kiln status studies. First row starved with empty open inlet, second row blocked with shut output. No motion, flame or cargo. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 54 · kiln-work · create_image_pro

Low top-down 3/4 pixel art on a square grid, 256x256 px, 4 columns by 4 rows of 64x64 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Working kiln, drum turns beneath vent. Rows advance through one continuous loop. Keep ports fixed. No duplicated endpoint or painted cargo. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 55 · assembler-stops · create_image_pro

Low top-down 3/4 pixel art on a square grid, 256x128 px, 4 columns by 2 rows of 64x64 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. assembler status studies. First row starved with empty open inlet, second row blocked with shut output. No motion, flame or cargo. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 56 · assembler-work · create_image_pro

Low top-down 3/4 pixel art on a square grid, 256x256 px, 4 columns by 4 rows of 64x64 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Working assembler, jaws close then separate. Rows advance through one continuous loop. Keep ports fixed. No duplicated endpoint or painted cargo. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 57 · burner-stops · create_image_pro

Low top-down 3/4 pixel art on a square grid, 256x128 px, 4 columns by 2 rows of 64x64 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. burner status studies. First row starved with empty open inlet, second row blocked with shut output. No motion, flame or cargo. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 58 · burner-work · create_image_pro

Low top-down 3/4 pixel art on a square grid, 256x256 px, 4 columns by 4 rows of 64x64 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Working burner, flame shifts inside fuel cup. Limit sodium to 8 pixels inside the flame. Rows advance through one continuous loop. Keep ports fixed. No duplicated endpoint or painted cargo. Palette of ink, iron, steel, steel_hi, bone, rust, tallow, sodium. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 59 · straight-work · create_image_pro

Low top-down 3/4 pixel art on a square grid, 128x256 px, 4 columns by 8 rows of 32x32 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Working straight, cleats advance 4 px per frame. Rows advance through one continuous loop. Keep ports fixed. No duplicated endpoint or painted cargo. Palette of ink, iron, steel, steel_hi, bone, rust. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 60 · corner-work · create_image_pro

Low top-down 3/4 pixel art on a square grid, 128x256 px, 4 columns by 8 rows of 32x32 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Working corner, cleats advance 4 px per frame around bend. Rows advance through one continuous loop. Keep ports fixed. No duplicated endpoint or painted cargo. Palette of ink, iron, steel, steel_hi, bone, rust. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 61 · splitter-stops · create_image_pro

Low top-down 3/4 pixel art on a square grid, 128x64 px, 4 columns by 2 rows of 32x32 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. splitter status studies. First row starved with empty open inlet, second row blocked with shut output. No motion, flame or cargo. Palette of ink, iron, steel, steel_hi, bone, rust. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.

### 62 · splitter-work · create_image_pro

Low top-down 3/4 pixel art on a square grid, 128x128 px, 4 columns by 4 rows of 32x32 px cells, zero gutter, read across then down. Columns face south, east, north, west independently drawn. Working splitter, fork alternates outputs. Rows advance through one continuous loop. Keep ports fixed. No duplicated endpoint or painted cargo. Palette of ink, iron, steel, steel_hi, bone, rust. Continuous 1 px ink outline. Plant base on last row at bottom centre. Three self-shading steps per material, upper left brightest, steel_hi inner edge. Transparent background. Avoid cast shadows, baked light, glow, text, gore, dithering and isometric diamonds.
