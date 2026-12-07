# Review round 2

No `data/*.json` values were changed. I1–I17 and S1 still pass, so the review-1 quota and growth recalibration stays as it is.

The harness text moved because the rules changed:

- A blackout (`r == 0`) runs every drill at `drill.unpowered.speedMult` (0.25), including ore and calcite, and that fraction is what counts as noise and worked. Any power at all scales every drill by `r`, so a deep brownout no longer floors tallow above the ore rate.
- Day Hold, from Restless up, multiplies ribs, weeping and deep-rim output by `dayHold.rateMult` during the Day. The withheld part is recorded as Held.
- The Gland tap multiplies drill throughput by `productionSpeedMult`. Power and noise stay on wall-clock seconds.
- A night seed's age is drawn across Dusk, Night and Dawn, so a just-planted fuzz can show up. Dawn extraction is counted with the night seeds.
- Hatch A drops out of the lamp budget at Dawn 2, at the same moment the letter flips. The cycle-3 and cycle-4 reference power groups change with that. Starting stock is cycles 1–2 and did not move.
