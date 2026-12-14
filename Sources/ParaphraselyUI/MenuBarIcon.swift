import AppKit

/// The menu bar glyph: the app icon's pilcrow, drawn in code as a one-colour template image so the
/// system tints it for a light, dark or highlighted menu bar. Like the app icon it has a lighter copy
/// of the pilcrow behind it, up and to the left. Geometry is in points, y down, and
/// every stem edge sits on a whole point so the glyph is crisp at 1x.
public enum MenuBarIcon {
    // The pilcrow is 10 × 14: a left half-disc bowl, two 2 pt stems with a 2 pt gap.
    static let glyphHeight: CGFloat = 14
    static let stemWidth: CGFloat = 2
    static let gapWidth: CGFloat = 2
    static let bowlRadius: CGFloat = 4
    static let cornerRadius: CGFloat = 1

    /// The lighter copy behind the pilcrow: one stem pitch left and 2 pt up.
    static let echoOffset = CGSize(width: -4, height: -2)
    static let echoAlpha: CGFloat = 0.4

    /// The canvas leaves a 1 pt margin around the pilcrow and its copy.
    static let canvasSize = CGSize(width: 16, height: 18)
    static let frontOrigin = CGPoint(x: 5, y: 3)

    /// The pilcrow's stems, as x ranges in canvas points.
    static var leftStem: ClosedRange<CGFloat> {
        let x = frontOrigin.x + bowlRadius
        return x...(x + stemWidth)
    }
    static var rightStem: ClosedRange<CGFloat> {
        let x = leftStem.upperBound + gapWidth
        return x...(x + stemWidth)
    }
    /// A y in canvas points through the stems below the bowl and above their rounded ends.
    static var stemRow: CGFloat { frontOrigin.y + 10.5 }

    /// The image the status item shows.
    public static func makeImage() -> NSImage {
        let image = NSImage(size: canvasSize, flipped: true) { _ in
            draw()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Paraphrasely"
        return image
    }

    /// The icon drawn into a transparent bitmap at `scale` pixels per point.
    public static func raster(scale: Int) -> NSBitmapImageRep? {
        let image = makeImage()
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(image.size.width) * scale,
                pixelsHigh: Int(image.size.height) * scale, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        rep.size = image.size
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(origin: .zero, size: image.size))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static func draw() {
        let front = pilcrow(at: frontOrigin)
        let echo = pilcrow(
            at: CGPoint(x: frontOrigin.x + echoOffset.width, y: frontOrigin.y + echoOffset.height))
        NSColor.black.withAlphaComponent(echoAlpha).setFill()
        echo.fill()
        NSColor.black.setFill()
        front.fill()
    }

    /// The pilcrow with its top-left corner at `origin`: flat top bar with a rounded top-right
    /// corner, a round-topped gap, round stem bottoms and a half-disc bowl.
    private static func pilcrow(at origin: CGPoint) -> NSBezierPath {
        let r = bowlRadius
        let c = cornerRadius
        let k: CGFloat = 0.5523
        let right = r + 2 * stemWidth + gapWidth
        let gapTop: CGFloat = 3
        let bottom = glyphHeight
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + x, y: origin.y + y)
        }
        let path = NSBezierPath()
        path.move(to: p(r, 0))
        path.line(to: p(right - c, 0))
        path.curve(
            to: p(right, c), controlPoint1: p(right - c + k * c, 0),
            controlPoint2: p(right, c - k * c))
        path.line(to: p(right, bottom - c))
        // Right stem's round end, then up its inner edge to the gap's round top.
        let rx = right - c
        path.curve(
            to: p(rx, bottom), controlPoint1: p(right, bottom - c + k * c),
            controlPoint2: p(rx + k * c, bottom))
        path.curve(
            to: p(rx - c, bottom - c), controlPoint1: p(rx - k * c, bottom),
            controlPoint2: p(rx - c, bottom - c + k * c))
        let gapLeft = r + stemWidth
        let gapRight = gapLeft + gapWidth
        let gapMid = (gapLeft + gapRight) / 2
        let gc = gapWidth / 2
        path.line(to: p(gapRight, gapTop + gc))
        path.curve(
            to: p(gapMid, gapTop), controlPoint1: p(gapRight, gapTop + gc - k * gc),
            controlPoint2: p(gapMid + k * gc, gapTop))
        path.curve(
            to: p(gapLeft, gapTop + gc), controlPoint1: p(gapMid - k * gc, gapTop),
            controlPoint2: p(gapLeft, gapTop + gc - k * gc))
        // Left stem down, round end, then up its outer edge to the bowl.
        let lc = stemWidth / 2
        let lmid = r + lc
        path.line(to: p(gapLeft, bottom - lc))
        path.curve(
            to: p(lmid, bottom), controlPoint1: p(gapLeft, bottom - lc + k * lc),
            controlPoint2: p(lmid + k * lc, bottom))
        path.curve(
            to: p(r, bottom - lc), controlPoint1: p(lmid - k * lc, bottom),
            controlPoint2: p(r, bottom - lc + k * lc))
        path.line(to: p(r, 2 * r))
        path.curve(
            to: p(0, r), controlPoint1: p(r - k * r, 2 * r), controlPoint2: p(0, r + k * r))
        path.curve(
            to: p(r, 0), controlPoint1: p(0, r - k * r), controlPoint2: p(r - k * r, 0))
        path.close()
        return path
    }
}
