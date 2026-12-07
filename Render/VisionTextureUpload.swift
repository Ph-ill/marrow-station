import MarrowSim
import SpriteKit

/// Stage a new immutable-in-use texture. Callers publish it and its window together at a frame
/// boundary, after this main-thread completion; the active texture is never modified in place.
enum VisionTextureUpload {
    static func fill(_ texture: SKMutableTexture, bytes: [UInt8], completion: @escaping (Bool) -> Void) {
        texture.modifyPixelData { pointer, length in
            let copied = VisionTextureCopy.copy(bytes, to: pointer, length: length)
            DispatchQueue.main.async { completion(copied) }
        }
    }
}
