import MarrowSim
import simd
import SpriteKit

/// One vision pass on the flattened world, never on individual tiles or sprites.
/// `gl_FragCoord` is the destination framebuffer coordinate when SKEffectNode composites its
/// children. R = lamp light, G = memory, B = tile LOS; texel-centre reads prevent rock-edge leaks.
/// A cached silhouette mask carries foot tiles for sprites; terrain retains pixel sampling.
/// `VisionCone.amount` is the CPU twin of `coneAmount` below.
enum VisionShader {
    /// Buffer row 0 of the visibility texture is the south edge. Set to 1 if a device shows the lamp
    /// pool mirrored vertically through the sprites.
    static let flipY: Float = 0
    /// How bright a dark tile is inside the cone. Lamp light can still go higher, up to 1.
    static let coneBrightness: Float = 0.85

    // SpriteKit injects uniforms from SKUniform; do not redeclare them in GLSL.
    static let source = """
    float coneAmount(vec2 delta, float aim, float halfAngle, float radius, float soft) {
        float dist = length(delta);
        if (dist < 0.0001) return 1.0;
        float ang = atan(delta.y, delta.x) - aim;
        float diff = abs(atan(sin(ang), cos(ang)));
        float angSoft = soft / dist;
        float radial = 1.0 - smoothstep(radius - soft, radius + soft, dist);
        float angular = 1.0 - smoothstep(halfAngle - angSoft, halfAngle + angSoft, diff);
        return clamp(radial * angular, 0.0, 1.0);
    }

    void main() {
        vec4 base = SKDefaultShading();
        vec4 color = vec4(0.0);
        if (base.a >= 0.5) {
            vec2 scene = u_sceneOrigin + gl_FragCoord.xy * u_scenePerPixel;

            vec2 samplePoint = scene;
            vec2 footUV = (scene - u_footBounds.xy) / u_footBounds.zw;
            if (footUV.x >= 0.0 && footUV.y >= 0.0 && footUV.x < 1.0 && footUV.y < 1.0) {
                vec4 foot = texture2D(u_feet, footUV);
                if (foot.b > 0.5) {
                    vec2 tile = floor(foot.rg * 255.0 + 0.5) - vec2(128.0);
                    samplePoint = vec2(tile.x + 0.5, u_geometry.x - tile.y - 0.5) * u_geometry.y;
                }
            }
            float mx = floor(samplePoint.x / u_geometry.y);
            float my = u_geometry.x - 1.0 - floor(samplePoint.y / u_geometry.y);
            vec2 texel = vec2(mx - u_originMap.x, (u_originMap.y + u_texSize.y - 1.0) - my);

            vec4 vis = vec4(0.0, 0.0, 0.0, 1.0);
            if (texel.x >= 0.0 && texel.y >= 0.0 && texel.x < u_texSize.x && texel.y < u_texSize.y) {
                vec2 uv = (floor(texel) + vec2(0.5)) / u_texSize;
                uv.y = mix(uv.y, 1.0 - uv.y, u_geometry.z);
                vis = texture2D(u_vision, uv);
            }

            float propagated = vis.r;
            float remembered = vis.g;
            float los = vis.b;
            float losGate = (u_fallback > 0.5) ? 1.0 : los;
            vec2 tileCenter = vec2((mx + 0.5) * u_geometry.y, (u_geometry.x - my - 0.5) * u_geometry.y);
            float coneAmt = coneAmount((samplePoint - u_player) / u_geometry.y, u_aim, u_cone.x, u_cone.y, u_cone.z) * losGate;
            float tileDist = length((tileCenter - u_player) / u_geometry.y);
            float perc = u_perception.z;
            if (propagated >= u_levels.z) perc = u_perception.x;
            else if (propagated >= u_levels.w) perc = u_perception.y;
            float lampVis = (tileDist <= perc && los > 0.5) ? 1.0 : 0.0;
            float reveal = clamp(max(lampVis, coneAmt), 0.0, 1.0);
            float seenLight = (u_fallback > 0.5) ? propagated : propagated * los;
            float brightness = mix(seenLight, max(seenLight, u_geometry.w), coneAmt);
            vec3 lit = base.rgb * clamp(brightness, 0.0, 1.0);

            float luma = dot(base.rgb, vec3(0.299, 0.587, 0.114));
            vec3 grey = vec3(luma, luma, luma);
            vec3 memoryRGB = mix(base.rgb, grey, u_levels.y) * u_levels.x;
            vec3 hiddenRGB = (remembered > 0.5) ? memoryRGB : u_unseen;
            color = vec4(mix(hiddenRGB, lit, reveal) * base.a, base.a);
        }
        gl_FragColor = color;
    }
    """

    static func parseHex(_ text: String) -> SIMD3<Float>? {
        guard text.count == 7, text.first == "#" else { return nil }
        guard let value = UInt32(text.dropFirst(), radix: 16) else { return nil }
        return SIMD3(Float((value >> 16) & 0xFF) / 255, Float((value >> 8) & 0xFF) / 255, Float(value & 0xFF) / 255)
    }
}

/// Owns the sole effect node. OFF bypasses its offscreen/composite work entirely, drawing the
/// same children with default shading. Rasterization caching stays disabled as the cone moves.
final class VisionMaterial {
    let world = SKEffectNode()
    private let shader: SKShader
    let lighting: VisionLighting?
    private let feet = SKUniform(name: "u_feet", texture: SKTexture(data: Data([0, 0, 0, 255]), size: CGSize(width: 1, height: 1)))
    private let footBounds = SKUniform(name: "u_footBounds", vectorFloat4: SIMD4<Float>(0, 0, 1, 1))
    private let visionTex: SKUniform
    private let sceneOrigin: SKUniform
    private let scenePerPixel: SKUniform
    private let player: SKUniform
    private let aim: SKUniform
    private let fallback: SKUniform
    private let originMap: SKUniform
    private let texSize: SKUniform

    init(tuning: UIFile.Vision, tilePt: Double, arenaTilesY: Int, smoothLighting: Bool = false) {
        let lighting = smoothLighting ? VisionLighting(tuning: tuning, tilePt: tilePt, rows: arenaTilesY) : nil
        self.lighting = lighting
        let source = lighting == nil ? VisionShader.source : VisionLightingShader.source
        let unseen = VisionShader.parseHex(tuning.memory.unseenColour) ?? SIMD3<Float>(18.0 / 255, 8.0 / 255, 9.0 / 255)
        let night = tuning.cone.night
        let placeholder = SKTexture(data: Data([0, 0, 0, 255]), size: CGSize(width: 1, height: 1))
        let visionTex = SKUniform(name: "u_vision", texture: placeholder)
        let sceneOrigin = SKUniform(name: "u_sceneOrigin", vectorFloat2: SIMD2<Float>(0, 0))
        let scenePerPixel = SKUniform(name: "u_scenePerPixel", vectorFloat2: SIMD2<Float>(1, 1))
        let player = SKUniform(name: "u_player", vectorFloat2: SIMD2<Float>(0, 0))
        let aim = SKUniform(name: "u_aim", float: 0)
        let fallback = SKUniform(name: "u_fallback", float: 0)
        let originMap = SKUniform(name: "u_originMap", vectorFloat2: SIMD2<Float>(0, 0))
        let texSize = SKUniform(name: "u_texSize", vectorFloat2: SIMD2<Float>(1, 1))
        let uniforms: [SKUniform] = [
            feet, footBounds, visionTex, sceneOrigin, scenePerPixel, player, aim, fallback, originMap, texSize,
            // Packed scalar layout shared by both sources:
            // geometry = rows / tile points / flip Y / cone brightness
            // cone = half angle / radius / soft edge / reserved
            // perception = lit / dim / dark tile range / reserved
            // levels = memory brightness / desaturation / lit threshold / dim threshold
            // SpriteKit assigns Metal buffer slots to individual uniforms.
            SKUniform(name: "u_geometry", vectorFloat4: SIMD4(Float(arenaTilesY), Float(tilePt), VisionShader.flipY, VisionShader.coneBrightness)),
            SKUniform(name: "u_cone", vectorFloat4: SIMD4(Float(night.halfAngle), Float(night.radius), Float(tuning.coneSoftEdgeTiles), 0)),
            SKUniform(name: "u_perception", vectorFloat4: SIMD4(Float(tuning.perceptionTiles.lit), Float(tuning.perceptionTiles.dim), Float(tuning.perceptionTiles.dark), 0)),
            SKUniform(name: "u_levels", vectorFloat4: SIMD4(Float(tuning.memory.brightness), Float(tuning.memory.desaturate), Float(tuning.lightLevels.lit), Float(tuning.lightLevels.dim))),
            SKUniform(name: "u_unseen", vectorFloat3: unseen),
        ]
        // Supply the complete interface at creation, before either scene can render/copy it.
        // 15 uniforms for the legacy pass, 25 for smooth lighting; leave room for SK builtins.
        let shader = SKShader(source: source, uniforms: uniforms + (lighting?.uniforms ?? []))
        self.shader = shader
        self.visionTex = visionTex
        self.sceneOrigin = sceneOrigin
        self.scenePerPixel = scenePerPixel
        self.player = player
        self.aim = aim
        self.fallback = fallback
        self.originMap = originMap
        self.texSize = texSize
        world.shouldRasterize = false
        world.shouldEnableEffects = true
        world.shader = shader
    }

    /// OFF uses SpriteKit's default shading on the exact same nodes and textures.
    func setEnabled(_ enabled: Bool) {
        world.shouldEnableEffects = enabled
        world.shader = enabled ? shader : nil
        pushCopy()
    }

    func setFeet(sprites: [(node: SKSpriteNode, image: VisionFootMask.Image)], tilePt: CGFloat, arenaRows: Int,
                 footTiles: [ObjectIdentifier: TilePoint] = [:]) {
        let (texture, bounds) = VisionFootMask.build(sprites: sprites, tilePt: tilePt, arenaRows: arenaRows,
                                                     footTiles: footTiles, indexed: lighting != nil)
        lighting?.setSprites(sprites.map { $0.node }, footTiles: footTiles)
        feet.textureValue = texture
        footBounds.vectorFloat4Value = SIMD4(Float(bounds.minX), Float(bounds.minY), Float(bounds.width), Float(bounds.height))
        pushCopy()
    }

    func attach(texture: SKTexture) {
        texture.filteringMode = .nearest
        visionTex.textureValue = texture
        pushCopy()
    }

    func setFallback(_ on: Bool) {
        fallback.floatValue = on ? 1 : 0
        pushCopy()
    }

    func setFrame(sceneOrigin: SIMD2<Float>, scenePerPixel: SIMD2<Float>, player: SIMD2<Float>, aim: Float,
                  originMap: SIMD2<Float>, texSize: SIMD2<Float>) {
        self.sceneOrigin.vectorFloat2Value = sceneOrigin
        self.scenePerPixel.vectorFloat2Value = scenePerPixel
        self.player.vectorFloat2Value = player
        self.aim.floatValue = aim
        self.originMap.vectorFloat2Value = originMap
        self.texSize.vectorFloat2Value = texSize
        pushCopy()
    }

    /// SpriteKit may copy the shader on assignment. Only the single composite can need syncing.
    private func pushCopy() {
        guard let copy = world.shader, copy !== shader else { return }
        let pairs = shader.uniforms.map { uniform in (uniform.name, uniform) }
        let source = Dictionary(pairs, uniquingKeysWith: { first, _ in first })
        for dest in copy.uniforms {
            guard let from = source[dest.name] else { continue }
            switch from.uniformType {
            case .float:
                dest.floatValue = from.floatValue
            case .floatVector2:
                dest.vectorFloat2Value = from.vectorFloat2Value
            case .floatVector3:
                dest.vectorFloat3Value = from.vectorFloat3Value
            case .floatVector4:
                dest.vectorFloat4Value = from.vectorFloat4Value
            case .texture:
                dest.textureValue = from.textureValue
            default:
                break
            }
        }
    }
}
