# Review R1 balance changes

| Setting | Before | After | Reason |
|---|---:|---:|---|
| Q4 wire credit | 1,120 | 830 | One Port and one belt carry 4 items/s, or 900 items across Dusk and Night. The revised order leaves time to replace cargo lost in transit, including on the tapped route. |
| Q4 gear credit | 380 | 390 | The extra gear keeps the Day-only margin within 0.35 after the wire reduction. Together the two items need 813⅓ physical items at the night premium. |
| Growth spread probability per neighbour per step | 0.001 | 0.0007 | Successful Feeders and Knocking now leave seeds. Slower spread keeps the following Day’s pruning inside the existing workload and construction limits. |

The reference build now identifies the return belts shared by the Shallows, Ribs and second C7 expansions. This records their connections without adding machinery or construction cost. The rate model mixes cargo proportionally within a tick. Surviving inputs produce a batch that travels on the return belt the next tick.

The canonical seeds (7, 11, 23) and the twelve extra seeds listed in GDD §6.3 pass the original balance thresholds. Appendix A contains the regenerated canonical run.
