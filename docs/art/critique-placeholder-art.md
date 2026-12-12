# Why the first pass misses

The most readable feature in the room should be the operator’s route to safety. In this set it is the Visitor’s skull.

![Idle views south, east, north, west above the same Visitor views. Lit, snuffed, severed, flesh, plating and rock below.](critique-contact-sheet.png)

Pillow composite of the original `Art/placeholder` PNGs on void, 4× nearest with no lighting. Rows use idle frame 00 in S/E/N/W order, then the three lamp states and three terrain files. Compare the separate [station preview](station-room.png), which excludes actors and lighting.

## What to keep

Pillow found **58/58** within the locked 24 colours, alpha only 0/255. All 55 actors and lamps meet the bottom row. The 32 player files (idle and walk, four frames each way), 20 Visitor files (idle one, creep four each way) and three lamp stems match `Render/PlaceholderArt.swift` and DarkSliceScene. The three terrain squares are 32×32. Four cardinal views suit the loader. V1’s eight-way player remains future work.

## What breaks

* **Visitor.** `visitor_idle_s_00.png` has sockets and a nasal hole. East and west show a jaw in profile. North shows the back of the same bone dome, without visible facial features. All four show a skull and a complete humanoid, violating GDD §§2, 8.6 and 10. The south idle has 149 bone pixels and zero ink boundary coverage. Reducing the palette alone cannot hide anatomy.
* **Player.** In `player_idle_s_00.png`, 270 of 635 opaque pixels are ink and 93 are bone. The helmet floats above a dark blob when the arms merge with the trunk. Give the shoulder and wrist separate value breaks. Both actors read as a round head over two arms and trouser legs. Their south idle opaque boxes are 18×47 and 27×65. The Visitor is measurably taller (1.38×), yet the shared proportions and similar scale make it look like another worker. Change the body plan.
* **Scale.** Player 32×64 misses v1’s 32×48 target despite fitting its subgrid. Visitor 64×80 exceeds the old 32–64 glimpse brief, which never specified a walking actor. `SlicePresentation.actorScale` doubles both, so every character pixel spans two tile pixels per axis. The lamps keep native density.
* **Lamp.** `lamp_lit.png` and `lamp_snuffed.png` put a 14×58 silhouette on 32×64. A little lantern on a stick gives no sense of bolted station hardware. Lit spends 23 pixels on sodium_core. `lamp_severed.png` expands to 48×64 for a 26×51 bent stick. All three have zero ink boundary coverage. Keep one socket and break the cage instead.
* **Ground.** `terrain_flesh.png` uses bruise for 895/1024 pixels with straight joints like bricks. `terrain_rock.png` repeats squared blocks. `terrain_plating.png` uses steel for 983/1024. The actual Tiled deck (cell 0 of `Art/station/station.png`) also uses steel for 884/1024. The room repeats that flat bright plate behind every suit. Recess the field and interrupt the joins.

## Contrast against the dominant floor colour

Python transformed every opaque pixel and the steel floor with the [checklist functions](review-checklist.md), averaged the transformed pixel luminances, then took the ratio against steel. These are mean-to-floor ratios rounded to three decimals, separate from the bright-area gate against void. The memory column is a diagnostic preview only. Values near 1 explain why small details disappear even when isolated highlights pass.

| Frame | Lit 1 | Dim .40 | Dark .13 | Memory .055 |
|---|---:|---:|---:|---:|
| player_idle_s_00 | 1.008 | 1.035 | 1.019 | 1.011 |
| visitor_idle_s_00 | 1.079 | 1.005 | 1.007 | 1.005 |
| lamp_lit | 1.216 | 1.047 | 1.000 | 1.003 |
| lamp_snuffed | 1.080 | 1.042 | 1.013 | 1.007 |
| lamp_severed | 1.076 | 1.041 | 1.013 | 1.007 |
