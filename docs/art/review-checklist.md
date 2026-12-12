# Sprite review · Phill

Judge each delivered frame after cleanup. Keep raw candidates for comparison. The gates and scores here are proposed review policy. See [bible §§2–6](style-bible.md) for the drawing rules, shader sources, class palettes and playback table. Record a failure even when the sheet looks good enlarged.

## Hard fails

Reject for any failed applicable H check. Mark a check pending if it requires a clip, approved reference or device that is still missing. A still can receive concept approval without release approval.

| ID | Pass only if |
|---|---|
| H1 | After joint quantization, zero off-palette visible pixels, alpha only 0/255, no empty frame. Count visible colours including ink against the class cap and check the actual names against §6. |
| H2 | Exact untrimmed canvas and footprint below. Feet or base touch the last row. Centre the footprint under the pivot. Overlay a 32 px grid and reject any side or south spill. Standing heights and helmet match §6. |
| H3 | At least 90% of exposed entity boundary pixels are ink. At 4× nearest, reject double outlines, dither, soft edges and mixed texel sizes. Check selective wall cuts and seamless ground separately. |
| H4 | Pass the bright area and native silhouette tests below. Check both lamp-on and lamp-out. |
| H5 | With only the foot cell revealed, the entire sprite follows it. With only the head cell revealed, no detail survives the fade. No creature in memory. |
| H6 | GDD §§2, 8.6, 10 hold on every still, facing and frozen frame. Visitor stays incomplete with no face, skull, eyes, teeth or gore. No baked light, halo, glow, cast shadow, text or HUD in world art. Emission stays on actual sources. |
| H7 | Match the approved anchor’s pixel scale, 1 px contour where applicable, three solid shading steps and upper-left light. Compare as described below. |
| H8 | Supply independently drawn S/E/N/W wherever specified, including ports. No mirrored or rotated substitutions. Single-view props and fixed cells need no other views. Defer diagonals until the eight-view job. |
| H9 | Exact count and playback per §6. Loop closes, no duplicate frames within a moving clip, no sliding base, no index gaps. |
| H10 | State can be named from shape with colour removed. Trace a belt through the turn. Verify output direction, repair cue, or health pose as applicable. |
| H11 | Station IDs, names, blocked and ground match TSX. Stamp adjacent terrain in a 3×3 repeat. No gaps, boxed floors or false obstacles. Run the exporter check on the integrated sheet. |

**Geometry and colour caps** (from bible §6). Player 32×48, width ≤26, 8 colours. Visitor 32×64, width ≤24, 6. Lamp and relay 32×48, width ≤28, 8 and 7 respectively. These occupy 1×1 each. Production machines including burner 64×64, 2×2, 8. Belts and splitter 32×32, 1×1, 6. Static cells 32×32, 1×1, 5 for terrain and floor, 6 for wall and fixture.

**H4 method.** Against void transformed the same way, require ≥10% of opaque pixels to be at least as bright as steel_hi by luminance contrast. This proposed area floor leaves room for a continuous rim even on a dark object. At 1× hide filenames and ask the reviewer to name the class and point to its §4 distinguishing shape on void and deck in Lit and Dim. In visible Dark require the outline of that feature to remain traceable. A single bright helmet cannot pass for a whole operator. For ground, clutter and solid-shell skip the area minimum and check that the lane or obstruction is clear beside a wall. In the memory preview trace static wall versus floor only. Test actors on the same memory transform for palette headroom, then verify actual disappearance in H5.

Compute relative luminance Y after the RGB transform in §4. Ratio = (higher Y + .05)/(lower Y + .05). Exact thresholds use the function below without rounding. In order, steel_hi against void gives 5.45134, 1.70931, 1.11187 and 1.04061 to five decimals. These are comparative pixel tests, not human visibility guarantees.

**H5 on device.** Sweep the cone across the base, then put a wall between viewer and foot with the top over a lit cell. Wait for the 75 ms time constant fade to settle. Repeat at lamp radius, then inspect remembered ground. Check with smooth lighting enabled. Do not infer visibility from the nearby floor alone.

**H7 and H8.** Align the approved south player and candidate at their bases on a native grid. Count helmet rows (12 for standing player) and compare bounding boxes to §6, using each class’s own proportions. Trace a horizontal cut across a raised part to count the rim and three material values. Check the brightest plane sits upper left in every view. Compare visible colour IDs to the class subset, including shared ink and steel_hi on entities. Ground instead gets two values per material and no directional shading. For the original anchor compare directly with the bible. Compare reflected east against west and rotated south against east. Reject exact transformed copies and inspect asymmetric fittings and light direction even when pixels differ.

**H9.** Align the same pivot across the clip and play twice at target fps. Require zero vertical drift at the contact row and ≤1 px lateral drift of the planted contact during its support phase. Compare RGBA frames pairwise for equality. Step last → first and reject a larger jump of the tracked moving part than the largest internal step, accounting for repeating belt cleats. Static holds, the one-frame idle and watched freeze are intentional. Actor filenames start at 00. Check the loader can reach every index.

## Mechanical screen

Save this block as `/tmp/check.py` and run `python3 /tmp/check.py` from repo root, or use `python3 /tmp/check.py machine path/to/drill*.png` on individual cells. Use belt for splitter, prop for station fixtures and floor for the single-colour solid-shell area exemption. Output gives canvas, alpha box (right and bottom exclusive), colour count, off-palette pixel count, ink percentage, four bright percentages and failures. Boundary means an opaque pixel touching transparency or canvas exterior in any cardinal direction. Check subsets, selective edges, heights, pivots and visual gates manually.

```python
from pathlib import Path
from PIL import Image
from collections import Counter
import sys
P = {n:tuple(bytes.fromhex(h[1:])) for h,n in
     (l.split() for l in Path('docs/art/palette.hex').read_text().splitlines()
      if l and not l.startswith('# '))}
spec = dict(player=(32,48,8,26), visitor=(32,64,6,24), lamp=(32,48,8,28),
            relay=(32,48,7,28), machine=(64,64,8,64), belt=(32,32,6,32),
            wall=(32,32,6,32), floor=(32,32,5,32), terrain=(32,32,5,32),
            prop=(32,32,6,32))
def render(c,f):
    y=sum(a*b for a,b in zip(c,(.299,.587,.114)))
    return tuple(.2*v+(x-.2*v)*f if f else .2*v+.055*(.1*x+.9*y)
                 for x,v in zip(c,P['void']))
def Y(c):
    def linear(x):
        x/=255
        return x/12.92 if x<=.04045 else ((x+.055)/1.055)**2.4
    return sum(linear(x)*k for x,k in zip(c,(.2126,.7152,.0722)))
def ratio(a,b):
    return (max(a,b)+.05)/(min(a,b)+.05)
def check(path,k):
    im=Image.open(path).convert('RGBA')
    w,h,budget,limit=spec[k]
    box=im.getchannel('A').getbbox()
    assert box, str(path)+' empty'
    pix={(x,y):im.getpixel((x,y))[:3] for y in range(im.height)
         for x in range(im.width) if im.getpixel((x,y))[3]}
    colors=Counter(pix.values())
    bad=sum(n for c,n in colors.items() if c not in P.values())
    edge=[c for (x,y),c in pix.items() if any((x+i,y+j) not in pix
          for i,j in [(1,0),(-1,0),(0,1),(0,-1)])]
    ink=edge.count(P['ink'])/len(edge)
    entity=k not in ('terrain','floor','wall','prop')
    flags=[]
    if bad or {a for _,a in im.getchannel('A').getcolors()}-{0,255}: flags.append('H1')
    if len(colors)>budget: flags.append('budget')
    if im.size!=(w,h): flags.append('size')
    if box[2]-box[0]>limit: flags.append('width')
    if entity and box[3]!=im.height: flags.append('base')
    if entity and ink<.9: flags.append('ink')
    scores=[]
    for f in (1,.4,.13,0):
        bg=Y(render(P['void'],f))
        cut=ratio(Y(render(P['steel_hi'],f)),bg)
        share=sum(n for c,n in colors.items() if Y(render(c,f))>bg and
                  ratio(Y(render(c,f)),bg)>=cut)/len(pix)
        scores.append(round(share*100,2))
        if (entity or k=='wall') and share<.1: flags.append('read'+str(f))
    print(path.name,im.size,box,len(colors),bad,round(ink*100,1),scores,flags)
if __name__=='__main__':
    for path in sorted(map(Path,sys.argv[2:]) if len(sys.argv)>1 else
                       Path('Art/placeholder').glob('*.png')):
        check(path,sys.argv[1] if len(sys.argv)>1 else path.stem.split('_')[0])
```

### Baseline run on Art/placeholder

All 58 pass locked colours and binary alpha. All 55 non-terrain images touch the bottom row. These are all flags printed by the block against proposed v2 rules, using stems and compact frame ranges.

| Files | Failures |
|---|---|
| All 32 player frames | size and budget (9–12 colours) |
| Player idle e02, n02, w00–03 and walk e03, n03, s00, s02–03, w00 | also ink |
| All 20 Visitor frames | size, budget (11–14) and ink. Also width except idle e00 and w00 |
| lamp_lit | size, ink and budget (10) |
| lamp_snuffed, lamp_severed | size, ink and all four bright area checks (9.13% and 9.36%) |
| terrain_rock | budget (6) |
| terrain_flesh, terrain_plating | no script flags |

A mechanical pass still allows a skull, a dark torso or a brick seam. See the [visual critique](critique-placeholder-art.md).

## Soft score and record

Award 1 for each yes, 0 otherwise. Does the primary shape read at the 0.8 preview? Does it survive a busy grate behind it? Does the eye find the intended focal point before surface wear? Does it sit beside the anchor without a change in texture density? Does it remain clear at the warm edge of the cone? Use the same scene for both variants. Approve at 4–5 with all applicable gates passed, revise at 0–3, reject any hard fail.

```text
Asset / filename / variant / revision
Reviewer / date / concept or release
Anchor revision / facing / frame range / playback
Canvas / box / pivot / footprint / palette IDs / alpha / ink %
Bright % lit / dim / dark / memory
Native identification / foot test / device
H1–H11 pass, fail, pending or N/A with reasons
Soft marks / total out of 5
Approve / revise / reject
Reason and exact change requested
```
