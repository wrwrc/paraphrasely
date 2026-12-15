import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Writes an endlessly looping animated GIF with ImageIO.
enum GIFWriter {
    struct Frame {
        let image: CGImage
        /// Seconds the frame stays up.
        let delay: Double
    }

    static func write(_ frames: [Frame], to url: URL) throws {
        guard
            let destination = CGImageDestinationCreateWithURL(
                url as CFURL, UTType.gif.identifier as CFString, frames.count, nil)
        else { throw RenderError.bitmap("gif destination") }
        let loop = [kCGImagePropertyGIFLoopCount as String: 0]
        CGImageDestinationSetProperties(
            destination, [kCGImagePropertyGIFDictionary as String: loop] as CFDictionary)
        for frame in frames {
            let timing = [kCGImagePropertyGIFDelayTime as String: frame.delay]
            CGImageDestinationAddImage(
                destination, frame.image,
                [kCGImagePropertyGIFDictionary as String: timing] as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else {
            throw RenderError.bitmap("gif finalize")
        }
    }
}
