/// SpriteKit GLSL, translated to Metal by SKShader. Uniforms are injected by SpriteKit.
/// The old M0.4 path remains available to its original pixel fixtures; production and the GPU
/// spike both enable this path. Constants here match VisionShadowMap (1024 rays, 7 rows, 24 tiles).
enum VisionLightingShader {
    // SpriteKit's Metal translator puts injected uniforms/varyings in main's scope.
    // Helpers accept only numeric values. Sampling macros expand inside main, where
    // SpriteKit exposes textures and other injected uniforms; never pass samplers to helpers.
    static let source = #"""
    float planeDepth(vec4 hit, vec2 direction) {
        if (hit.b < 0.1) return 48.0;
        float axial = dot(hit.rg, vec2(65280.0, 255.0)) * (24.0 / 65535.0);
        float cosine = hit.b < 0.5 ? abs(direction.x) : abs(direction.y);
        return axial / max(cosine, 0.00001);
    }

    // Compare BEFORE interpolating at a silhouette discontinuity: interpolating depth there
    // invents a diagonal hole through the wall. Within a face, planeDepth is exact per pixel.
    vec2 shadowTap(float angle, float distance, vec4 hitA, vec4 hitB) {
        float ray = fract(angle / 6.28318530718) * 1024.0;
        vec2 direction = vec2(cos(angle), sin(angle));
        float a = planeDepth(hitA, direction);
        float b = planeDepth(hitB, direction);
        // A narrow surface bias lights the exposed rock face, never a whole destination tile.
        float va = 1.0 - smoothstep(a + 0.025, a + 0.075, distance);
        float vb = 1.0 - smoothstep(b + 0.025, b + 0.075, distance);
        return vec2(mix(va, vb, fract(ray)), min(a, b));
    }

    vec2 shadowUV(float angle, float row) {
        float ray = fract(angle / 6.28318530718) * 1024.0;
        return vec2((floor(ray) + 1.5) / 1026.0, row);
    }

    // These macros expand only in main. Helpers above receive sampled colours, never textures.
    #define SHADOW_TAP(ANGLE, DISTANCE, ROW) shadowTap(ANGLE, DISTANCE, \
        texture2D(u_shadows, shadowUV(ANGLE, ROW)), \
        texture2D(u_shadows, shadowUV(ANGLE, ROW) + vec2(1.0 / 1026.0, 0.0)))

    // Small area source: contact stays crisp, penumbra grows behind the blocker. Three
    // bilinear comparison taps, at most SIX nearest reads, independent of ray length.
    #define SHADOW_AT(DELTA, ROW, RESULT) { \
        vec2 shadowDelta = (DELTA); \
        float shadowDistance = length(shadowDelta); \
        RESULT = 1.0; \
        if (shadowDistance >= 0.001 && u_fallback <= 0.5) { \
            float shadowAngle = atan(shadowDelta.y, shadowDelta.x); \
            vec2 centre = SHADOW_TAP(shadowAngle, shadowDistance, ROW); \
            float spread = clamp(0.045 * (shadowDistance - centre.y) / max(shadowDistance * centre.y, 0.05), 0.0, 0.018); \
            RESULT = centre.x; \
            if (spread >= 0.0001) { \
                RESULT = centre.x * 0.5 + 0.25 * (SHADOW_TAP(shadowAngle - spread, shadowDistance, ROW).x \
                                             + SHADOW_TAP(shadowAngle + spread, shadowDistance, ROW).x); \
            } \
        } \
    }

    float lightFalloff(float distance, float radius) {
        return (1.0 - smoothstep(radius * 0.45, radius, distance)) / (1.0 + 0.055 * distance * distance);
    }

    // Preserve distance/lit-state rejection before sampling each lamp's shadow row.
    #define ADD_LAMP(POINT, LAMP, ROW, LIGHT) { \
        vec4 lamp = (LAMP); \
        vec2 lampDelta = (POINT) - lamp.xy; \
        float lampDistance = length(lampDelta); \
        if (lamp.w > 0.0 && lampDistance < lamp.z) { \
            float lampShadow; \
            SHADOW_AT(lampDelta, ROW, lampShadow); \
            float lampAmount = lightFalloff(lampDistance, lamp.z) * lamp.w * lampShadow; \
            LIGHT += lampAmount * vec3(1.0, 0.78, 0.52); \
        } \
    }

    void main() {
        vec4 base = SKDefaultShading();
        if (base.a < 0.5) {
            gl_FragColor = vec4(0.0);
        } else {
            vec2 scene = u_sceneOrigin + gl_FragCoord.xy * u_scenePerPixel;
            vec2 point = scene / u_geometry.y;
            float footGate = 1.0, isSprite = 0.0;
            vec2 footUV = (scene - u_footBounds.xy) / u_footBounds.zw;
            if (footUV.x >= 0.0 && footUV.y >= 0.0 && footUV.x < 1.0 && footUV.y < 1.0) {
                vec4 mask = texture2D(u_feet, footUV);
                if (mask.b > 0.5) {
                    float index = dot(floor(mask.rg * 255.0 + 0.5), vec2(1.0, 256.0)) - 1.0;
                    vec4 foot = texture2D(u_footData, vec2((index + 0.5) / u_lighting.x, 0.5));
                    vec2 tile = floor(foot.rg * 255.0 + 0.5) - vec2(128.0);
                    point = vec2(tile.x + 0.5, u_geometry.x - tile.y - 0.5);
                    footGate = u_fallback > 0.5 ? 1.0 : foot.b;
                    isSprite = 1.0;
                }
            }

            vec2 delta = point - u_player / u_geometry.y;
            float distance = length(delta);
            float angle = atan(delta.y, delta.x) - u_aim;
            float difference = abs(atan(sin(angle), cos(angle)));
            float feather = u_cone.z / max(distance, 0.2);
            float cone = 1.0 - smoothstep(u_cone.x - feather, u_cone.x + feather, difference);
            float torch = cone * lightFalloff(distance, u_cone.y + u_cone.z) * u_lighting.y;
            float nearLight = 0.13 * (1.0 - smoothstep(0.15, u_perception.z, distance));
            float viewRange = 1.0 - smoothstep(u_perception.x - 1.0, u_perception.x, distance);
            float viewShadow = footGate;
            if (isSprite <= 0.5) {
                SHADOW_AT(delta, 0.5 / 7.0, viewShadow);
            }
            vec3 light = vec3(u_lighting.z * viewRange) + vec3(1.0, 0.93, 0.8) * torch + vec3(nearLight);
            // Fixed, unrolled budget. Distance/lit-state rejection happens before any shadow reads.
            ADD_LAMP(point, u_lamp0, 1.5 / 7.0, light);
            ADD_LAMP(point, u_lamp1, 2.5 / 7.0, light);
            ADD_LAMP(point, u_lamp2, 3.5 / 7.0, light);
            ADD_LAMP(point, u_lamp3, 4.5 / 7.0, light);
            ADD_LAMP(point, u_lamp4, 5.5 / 7.0, light);
            ADD_LAMP(point, u_lamp5, 6.5 / 7.0, light);
            light = clamp(light * viewShadow * viewRange, 0.0, 1.0);

            float remembered = 0.0;
            if (isSprite <= 0.5) {
                vec2 texel = vec2(scene.x / u_geometry.y - u_originMap.x,
                                 scene.y / u_geometry.y - u_geometry.x + u_originMap.y + u_texSize.y) - vec2(0.5);
                vec2 cell = floor(texel), blend = fract(texel);
                // Fade the render window border to zero rather than clamping remembered edge tiles.
                if (cell.x >= 0.0 && cell.y >= 0.0 && cell.x + 1.0 < u_texSize.x && cell.y + 1.0 < u_texSize.y) {
                    vec2 uv = (cell + vec2(0.5)) / u_texSize;
                    vec2 stepUV = 1.0 / u_texSize;
                    uv.y = mix(uv.y, 1.0 - uv.y, u_geometry.z);
                    stepUV.y *= 1.0 - 2.0 * u_geometry.z;
                    float a = texture2D(u_vision, uv).g;
                    float b = texture2D(u_vision, uv + vec2(stepUV.x, 0.0)).g;
                    float c = texture2D(u_vision, uv + vec2(0.0, stepUV.y)).g;
                    float d = texture2D(u_vision, uv + stepUV).g;
                    remembered = mix(mix(a, b, blend.x), mix(c, d, blend.x), blend.y);
                }
            }
            float luma = dot(base.rgb, vec3(0.299, 0.587, 0.114));
            vec3 memory = mix(base.rgb, vec3(luma), 0.9) * min(u_levels.x, 0.055) * remembered;
            vec3 hidden = u_unseen * 0.2 + memory;
            vec3 rgb = mix(hidden, base.rgb, light);
            // Interleaved gradient noise: zero mean, about one 8-bit code value. No RNG in MarrowSim.
            float grain = fract(52.9829189 * fract(dot(gl_FragCoord.xy + u_grainPhase, vec2(0.06711056, 0.00583715)))) - 0.5;
            rgb = clamp(rgb + grain * (1.25 / 255.0), 0.0, 1.0);
            gl_FragColor = vec4(rgb * base.a, base.a);
        }
    }
    """#
}
