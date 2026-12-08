# Smooth lighting presentation

The dark slice and M0.4 GPU spike opt into `VisionLightingShader`; the original tile shader stays available for the original pixel fixtures. MarrowSim and its watched/seen/perception rules are unchanged. The only edits in DarkSliceScene select the renderer, provide light/frame data, and initialize/reset its occluders.

The composite evaluates the torch cone and distance attenuation at each fragment, independently of the 10 Hz vision texture. Angular wrap uses atan(sin(angle), cos(angle)), so rotating across ±π is continuous. Lamps use warm circular falloff; the player has a small dim surrounding light. Low-amplitude analytic flicker and roughly one 8-bit code value of grain are presentation-only. Bilinear sampling of the existing memory channel provides faint, desaturated remembered terrain (capped at 5.5%); it does not add a recent-seen timer to the simulation.

## Shadow technique and bounds

Rather than marching dozens of texture samples at every fragment, a CPU DDA builds a 1,024-angle polar shadow row for each light. Each ray stores the first blocker’s axis and face-plane distance in 16 bits. The shader intersects that plane at the fragment’s exact angle; long wall edges therefore do not inherit visibility-tile steps. At silhouettes it interpolates depth *comparisons*, avoiding the false diagonal openings caused by interpolating depth across a discontinuity. Three weighted angular comparison taps create a narrow penumbra that grows behind the blocker. This is an approximation to a small area light, with angular resolution and three taps as its quality limits; the solid geometry is still the square grid.

There are at most seven rows (player plus six nearest active lamps), 1,026 texels per row including wrap guards, 24 tiles of ray reach, and 72 DDA steps per ray. Static lamp rows are cached; the player row changes only when the position changes, never when aim rotates. The approximately 28 KB shadow texture is republished only after a row changes. The shader uses no loops: at most six nearest shadow reads per light, with unlit/out-of-radius lamps rejected before shadow sampling. All work stays in the existing single world composite. `setOccluders` must be called if solid geometry changes; the current slice calls it on creation and restart.

The alpha-coverage foot mask encodes a sprite-table index on the smooth path. That table carries the foot tile and an exponentially faded tile visibility decision (75 ms time constant). Every covered pixel of a tall sprite samples the same foot-tile lighting; its head never samples the terrain behind it. The decisions use the existing tile LOS, cone threshold, and perception rules, at the LOS update rate; fades do not mutate sim state. The original mask encoding remains available to legacy fixtures.

## SpriteKit shader interface

Both the dark slice and M0.4 spike create their shader through `VisionMaterial`, using `SKShader(source:uniforms:)` with the complete interface before assignment to the effect node. Static scalar settings occupy four float4 uniforms; foot count, torch intensity and ambient share another float4. The legacy path has 15 custom uniforms and the smooth path has 25 (including textures and six float4 lamps), leaving room below Metal's buffer-index limit for SpriteKit's own bindings. Float packing preserves the existing lamp positions, radii and flicker precision.

The failed smooth path attached 37 uniforms and read injected uniforms and `gl_FragCoord` inside helper functions. SpriteKit's Metal translation scopes these injected values to the fragment entry point, producing undeclared uniform errors and an undeclared generated `interpolated` reference. Passing `sampler2D` into helpers also fails because SpriteKit does not translate helper sampler parameters to Metal texture bindings. All texture reads now occur in `main()` (including shadow macros expanded inline there), and only `main()` reads injected symbols and calls `SKDefaultShading()`. Helpers accept plain float/vector values, including already sampled colours. Neither source declares SpriteKit uniforms or uses `interpolated` as a builtin. The per-fragment cone, attenuation, shadow comparisons, memory interpolation and grain calculations are preserved.

## Validation

- `cd MarrowSim && swift test`: 84 tests pass, no simulation source or test changes.
- `swiftc Render/VisionShadowMap.swift scripts/lighting-check/main.swift -o /tmp/vision-shadows && /tmp/vision-shadows`: face intersections, depth encoding, wrap, diagonal seam, bounds and frame-rate-independent fade checks.
- Swift frontend parsing of all changed Swift sources. The render helper/material also type-check against the built MarrowSim module with temporary SpriteKit interface stubs on Linux; this is not an Apple SDK build.
- VisionRenderCheck preserves the original fixture expectations and adds soft production-path checks for warm light, within-tile variation, wall occlusion and tall sprites.

An iOS build, real Metal pixel checks, visual review, and the iPhone 12 ≤1.5 ms GPU / 60 fps measurement remain device validation. The existing 1,000-sprite spike now measures the smooth shader; its OFF and fallback controls remain available. No performance claim is inferred from Linux tests.
