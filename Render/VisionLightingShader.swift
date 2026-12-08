/// SpriteKit GLSL, translated to Metal by SKShader. Uniforms are injected by SpriteKit.
/// The old M0.4 path remains available to its original pixel fixtures; production and the GPU
/// spike both enable this path. Constants here match VisionShadowMap (1024 rays, 7 rows, 24 tiles).
enum VisionLightingShader {
    // SpriteKit's Metal translator puts injected uniforms/varyings in main's scope.
    // Helpers take explicit arguments, including samplers; only main reads SK symbols.
    static let source = """
    float planeDepth(vec4 hit, vec2 direction) {
        if (hit.b < 0.1) return 48.0;
        float axial = dot(hit.rg, vec2(65280.0, 255.0)) * (24.0 / 65535.0);
        float cosine = hit.b < 0.5 ? abs(direction.x) : abs(direction.y);
        return axial / max(cosine, 0.00001);
    }

    // Compare BEFORE interpolating at a silhouette discontinuity: interpolating depth there
    // invents a diagonal hole through the wall. Within a face, planeDepth is exact per pixel.
    vec2 shadowTap(float angle, float distance, float row, sampler2D shadows) {
        float ray = fract(angle / 6.28318530718) * 1024.0;
        float x = (floor(ray) + 1.5) / 1026.0;
        vec2 direction = vec2(cos(angle), sin(angle));
        float a = planeDepth(texture2D(shadows, vec2(x, row)), direction);
        float b = planeDepth(texture2D(shadows, vec2(x + 1.0 / 1026.0, row)), direction);
        // A narrow surface bias lights the exposed rock face, never a whole destination tile.
        float va = 1.0 - smoothstep(a + 0.025, a + 0.075, distance);
        float vb = 1.0 - smoothstep(b + 0.025, b + 0.075, distance);
        return vec2(mix(va, vb, fract(ray)), min(a, b));
    }

    float shadowAt(vec2 delta, float row, sampler2D shadows, float fallback) {
        float distance = length(delta);
        if (distance < 0.001 || fallback > 0.5) return 1.0;
        float angle = atan(delta.y, delta.x);
        vec2 centre = shadowTap(angle, distance, row, shadows);
        // Small area source: contact stays crisp, penumbra grows behind the blocker. Three
        // bilinear comparison taps, at most SIX nearest reads, independent of ray length.
        float spread = clamp(0.045 * (distance - centre.y) / max(distance * centre.y, 0.05), 0.0, 0.018);
        if (spread < 0.0001) return centre.x;
        return centre.x * 0.5 + 0.25 * (shadowTap(angle - spread, distance, row, shadows).x
                                   + shadowTap(angle + spread, distance, row, shadows).x);
    }

    float lightFalloff(float distance, float radius) {
        return (1.0 - smoothstep(radius * 0.45, radius, distance)) / (1.0 + 0.055 * distance * distance);
    }

    vec3 lampLight(vec2 point, vec4 lamp, float row, sampler2D shadows, float fallback) {
        vec2 delta = point - lamp.xy;
        float distance = length(delta);
        if (lamp.w <= 0.0 || distance >= lamp.z) return vec3(0.0);
        float light = lightFalloff(distance, lamp.z) * lamp.w * shadowAt(delta, row, shadows, fallback);
        return light * vec3(1.0, 0.78, 0.52);
    }

    float memoryAt(vec2 scene, sampler2D vision, vec4 geometry, vec2 originMap, vec2 texSize) {
        vec2 texel = vec2(scene.x / geometry.y - originMap.x,
                         scene.y / geometry.y - geometry.x + originMap.y + texSize.y) - vec2(0.5);
        vec2 cell = floor(texel), blend = fract(texel);
        // Fade the small render window border to zero instead of clamping remembered edge tiles.
        if (cell.x < 0.0 || cell.y < 0.0 || cell.x + 1.0 >= texSize.x || cell.y + 1.0 >= texSize.y) return 0.0;
        vec2 uv = (cell + vec2(0.5)) / texSize;
        vec2 stepUV = 1.0 / texSize;
        uv.y = mix(uv.y, 1.0 - uv.y, geometry.z);
        stepUV.y *= 1.0 - 2.0 * geometry.z;
        float a = texture2D(vision, uv).g;
        float b = texture2D(vision, uv + vec2(stepUV.x, 0.0)).g;
        float c = texture2D(vision, uv + vec2(0.0, stepUV.y)).g;
        float d = texture2D(vision, uv + stepUV).g;
        return mix(mix(a, b, blend.x), mix(c, d, blend.x), blend.y);
    }

    void main() {
        vec4 base = SKDefaultShading();
        if (base.a < 0.5) {
            gl_FragColor = vec4(0.0);
            return;
        }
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
        float viewShadow = isSprite > 0.5 ? footGate : shadowAt(delta, 0.5 / 7.0, u_shadows, u_fallback);
        vec3 light = vec3(u_lighting.z * viewRange) + vec3(1.0, 0.93, 0.8) * torch + vec3(nearLight);
        // Fixed, unrolled budget. Distance/lit-state rejection happens before any shadow reads.
        light += lampLight(point, u_lamp0, 1.5 / 7.0, u_shadows, u_fallback);
        light += lampLight(point, u_lamp1, 2.5 / 7.0, u_shadows, u_fallback);
        light += lampLight(point, u_lamp2, 3.5 / 7.0, u_shadows, u_fallback);
        light += lampLight(point, u_lamp3, 4.5 / 7.0, u_shadows, u_fallback);
        light += lampLight(point, u_lamp4, 5.5 / 7.0, u_shadows, u_fallback);
        light += lampLight(point, u_lamp5, 6.5 / 7.0, u_shadows, u_fallback);
        light = clamp(light * viewShadow * viewRange, 0.0, 1.0);

        float remembered = isSprite > 0.5 ? 0.0 : memoryAt(scene, u_vision, u_geometry, u_originMap, u_texSize);
        float luma = dot(base.rgb, vec3(0.299, 0.587, 0.114));
        vec3 memory = mix(base.rgb, vec3(luma), 0.9) * min(u_levels.x, 0.055) * remembered;
        vec3 hidden = u_unseen * 0.2 + memory;
        vec3 rgb = mix(hidden, base.rgb, light);
        // Interleaved gradient noise: zero mean, about one 8-bit code value. No RNG in MarrowSim.
        float grain = fract(52.9829189 * fract(dot(gl_FragCoord.xy + u_grainPhase, vec2(0.06711056, 0.00583715)))) - 0.5;
        rgb = clamp(rgb + grain * (1.25 / 255.0), 0.0, 1.0);
        gl_FragColor = vec4(rgb * base.a, base.a);
    }
    """
}
