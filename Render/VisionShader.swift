import MarrowSim
import simd
import SpriteKit

/// One fragment shader for every tile layer and sprite (§12.4).
///
/// The visibility texture is sampled from `gl_FragCoord` (Metal framebuffer pixels, origin top-left). The CPU passes
/// the screen-to-texel transform, including independent signed viewport scales and origins, so the shader itself
/// stays a straight scale. Attributes and uniforms are not declared in the source: the translator
/// injects them from `SKAttribute` / `SKUniform`. R is propagated lamp light, G is remembered, B is
/// the viewer's line of sight.
/// The shader multiplies light by line of sight. Fallback skips that multiply for the cone only, which
/// is the GDD's fallback: the cone ignores per-tile line of sight. Nearest sampling is done by fetching
/// the texel centre, so a lit tile cannot bleed into the dark tile across a rock edge.
///
/// Tall sprites (`a_tall`) sample the foot tile instead of the fragment, so an overhang is lit or hidden
/// with the tile it stands on. `VisionCone.amount` is the CPU twin of `coneAmount` below.
enum VisionShader {
    /// Buffer row 0 of the visibility texture is the south edge. Set to 1 if a device shows the lamp
    /// pool mirrored vertically through the sprites.
    static let flipY: Float = 0
    /// How bright a dark tile is inside the cone. Lamp light can still go higher, up to 1.
    static let coneBrightness: Float = 0.85

    // Do not declare the attributes or uniforms. SpriteKit's GLSL-to-Metal translator injects them;
    // a handwritten `uniform` or `vec2 a_foot` is rewritten into Metal that does not compile
    // (`interpolated.a_foot` at program scope), and the sprite is then drawn unshaded.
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
            if (a_tall > 0.5) scene = a_foot;

            float mx = floor(scene.x / u_tilePt);
            float my = u_arenaTilesY - 1.0 - floor(scene.y / u_tilePt);
            vec2 texel = vec2(mx - u_originMap.x, (u_originMap.y + u_texSize.y - 1.0) - my);

            vec4 vis = vec4(0.0, 0.0, 0.0, 1.0);
            if (texel.x >= 0.0 && texel.y >= 0.0 && texel.x < u_texSize.x && texel.y < u_texSize.y) {
                vec2 uv = (floor(texel) + vec2(0.5)) / u_texSize;
                uv.y = mix(uv.y, 1.0 - uv.y, u_flipY);
                vis = texture2D(u_vision, uv);
            }

            float propagated = vis.r;
            float remembered = vis.g;
            float los = vis.b;
            float losGate = (u_fallback > 0.5) ? 1.0 : los;
            vec2 tileCenter = vec2((mx + 0.5) * u_tilePt, (u_arenaTilesY - my - 0.5) * u_tilePt);
            float coneAmt = coneAmount((scene - u_player) / u_tilePt, u_aim, u_halfAngle, u_radius, u_soft) * losGate;
            float tileDist = length((tileCenter - u_player) / u_tilePt);
            float perc = u_percDark;
            if (propagated >= u_levelLit) perc = u_percLit;
            else if (propagated >= u_levelDim) perc = u_percDim;
            float lampVis = (tileDist <= perc && los > 0.5) ? 1.0 : 0.0;
            float reveal = clamp(max(lampVis, coneAmt), 0.0, 1.0);
            float seenLight = (u_fallback > 0.5) ? propagated : propagated * los;
            float brightness = mix(seenLight, max(seenLight, u_coneBrightness), coneAmt);
            vec3 lit = base.rgb * clamp(brightness, 0.0, 1.0);

            float luma = dot(base.rgb, vec3(0.299, 0.587, 0.114));
            vec3 grey = vec3(luma, luma, luma);
            vec3 memoryRGB = mix(base.rgb, grey, u_desaturate) * u_memoryBrightness;
            vec3 hiddenRGB = (remembered > 0.5) ? memoryRGB : u_unseen;
            float hiddenA = (remembered > 0.5 || a_hideUnseen < 0.5) ? 1.0 : 0.0;
            vec4 mixed = mix(vec4(hiddenRGB, hiddenA), vec4(lit, 1.0), reveal);
            color = vec4(mixed.rgb * mixed.a, mixed.a);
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

/// The shared shader plus the uniforms it reads. One object covers every layer and sprite.
///
/// SpriteKit sometimes copies an `SKShader` when it is assigned to a node. The copy does not see later
/// writes to the original uniforms, so the first frames check each node's shader and, when it is a copy,
/// push the same values into that copy.
final class VisionMaterial {
    let shader: SKShader
    private let visionTex: SKUniform
    private let sceneOrigin: SKUniform
    private let scenePerPixel: SKUniform
    private let player: SKUniform
    private let aim: SKUniform
    private let fallback: SKUniform
    private let originMap: SKUniform
    private let texSize: SKUniform
    private var nodes: [SKSpriteNode] = []
    private var copies: [SKShader] = []
    private var shareChecksRemaining = 5
    private var didLogCopy = false

    init(tuning: UIFile.Vision, tilePt: Double, arenaTilesY: Int) {
        let shader = SKShader(source: VisionShader.source)
        shader.attributes = [
            SKAttribute(name: "a_foot", type: .vectorFloat2),
            SKAttribute(name: "a_tall", type: .float),
            SKAttribute(name: "a_hideUnseen", type: .float),
        ]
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
        shader.uniforms = [
            visionTex, sceneOrigin, scenePerPixel, player, aim, fallback, originMap, texSize,
            SKUniform(name: "u_arenaTilesY", float: Float(arenaTilesY)),
            SKUniform(name: "u_halfAngle", float: Float(night.halfAngle)),
            SKUniform(name: "u_radius", float: Float(night.radius)),
            SKUniform(name: "u_soft", float: Float(tuning.coneSoftEdgeTiles)),
            SKUniform(name: "u_coneBrightness", float: VisionShader.coneBrightness),
            SKUniform(name: "u_tilePt", float: Float(tilePt)),
            SKUniform(name: "u_flipY", float: VisionShader.flipY),
            SKUniform(name: "u_levelLit", float: Float(tuning.lightLevels.lit)),
            SKUniform(name: "u_levelDim", float: Float(tuning.lightLevels.dim)),
            SKUniform(name: "u_percLit", float: Float(tuning.perceptionTiles.lit)),
            SKUniform(name: "u_percDim", float: Float(tuning.perceptionTiles.dim)),
            SKUniform(name: "u_percDark", float: Float(tuning.perceptionTiles.dark)),
            SKUniform(name: "u_memoryBrightness", float: Float(tuning.memory.brightness)),
            SKUniform(name: "u_desaturate", float: Float(tuning.memory.desaturate)),
            SKUniform(name: "u_unseen", vectorFloat3: unseen),
        ]
        self.shader = shader
        self.visionTex = visionTex
        self.sceneOrigin = sceneOrigin
        self.scenePerPixel = scenePerPixel
        self.player = player
        self.aim = aim
        self.fallback = fallback
        self.originMap = originMap
        self.texSize = texSize
    }

    /// OFF uses SpriteKit's default shading on the exact same nodes and textures.
    func setEnabled(_ enabled: Bool) {
        for node in nodes { node.shader = enabled ? shader : nil }
        copies.removeAll()
        shareChecksRemaining = enabled ? 5 : 0
        resolveCopies()
        pushCopies()
    }

    func attach(texture: SKTexture) {
        texture.filteringMode = .nearest
        visionTex.textureValue = texture
        resolveCopies()
        pushCopies()
    }

    func setFallback(_ on: Bool) {
        fallback.floatValue = on ? 1 : 0
        resolveCopies()
        pushCopies()
    }

    func setFrame(sceneOrigin: SIMD2<Float>, scenePerPixel: SIMD2<Float>, player: SIMD2<Float>, aim: Float,
                  originMap: SIMD2<Float>, texSize: SIMD2<Float>) {
        self.sceneOrigin.vectorFloat2Value = sceneOrigin
        self.scenePerPixel.vectorFloat2Value = scenePerPixel
        self.player.vectorFloat2Value = player
        self.aim.floatValue = aim
        self.originMap.vectorFloat2Value = originMap
        self.texSize.vectorFloat2Value = texSize
        resolveCopies()
        pushCopies()
    }

    func apply(to node: SKSpriteNode, tall: Bool, hideUnseen: Bool, foot: SIMD2<Float>) {
        node.shader = shader
        nodes.append(node)
        node.setValue(SKAttributeValue(vectorFloat2: foot), forAttribute: "a_foot")
        node.setValue(SKAttributeValue(float: tall ? 1 : 0), forAttribute: "a_tall")
        node.setValue(SKAttributeValue(float: hideUnseen ? 1 : 0), forAttribute: "a_hideUnseen")
    }

    private func resolveCopies() {
        guard shareChecksRemaining > 0 else { return }
        shareChecksRemaining -= 1
        var found: [SKShader] = []
        for node in nodes {
            guard let copy = node.shader, copy !== shader else { continue }
            found.append(copy)
        }
        copies = found
        if !found.isEmpty, !didLogCopy {
            didLogCopy = true
            logLine("vision shader copied per node (\(found.count)); uniforms pushed to each copy")
        }
    }

    /// Copies every template uniform onto each per-node shader, including the cone angles set up once at init.
    private func pushCopies() {
        guard !copies.isEmpty else { return }
        let pairs = shader.uniforms.map { uniform in (uniform.name, uniform) }
        let source = Dictionary(pairs, uniquingKeysWith: { first, _ in first })
        for copy in copies {
            for dest in copy.uniforms {
                guard let from = source[dest.name] else { continue }
                switch from.uniformType {
                case .float:
                    dest.floatValue = from.floatValue
                case .floatVector2:
                    dest.vectorFloat2Value = from.vectorFloat2Value
                case .floatVector3:
                    dest.vectorFloat3Value = from.vectorFloat3Value
                case .texture:
                    dest.textureValue = from.textureValue
                default:
                    break
                }
            }
        }
    }
}
