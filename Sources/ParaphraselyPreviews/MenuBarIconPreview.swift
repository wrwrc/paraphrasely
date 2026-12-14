import AppKit
import ParaphraselyUI
import SwiftUI

/// A template image rasterised at an exact pixel density and tinted, as the menu bar would draw it.
@MainActor
func menuBarSample(scale: Int, tint: NSColor, background: NSColor) -> CGImage? {
    guard let mask = MenuBarIcon.raster(scale: scale) else { return nil }
    let width = mask.pixelsWide
    let height = mask.pixelsHigh
    guard
        let output = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)
    else { return nil }

    let fg = tint.usingColorSpace(.deviceRGB) ?? tint
    let bg = background.usingColorSpace(.deviceRGB) ?? background
    guard let source = mask.bitmapData, let target = output.bitmapData else { return nil }
    for y in 0..<height {
        for x in 0..<width {
            let a = CGFloat(source[y * mask.bytesPerRow + x * 4 + 3]) / 255
            let rgb = [
                (fg.redComponent, bg.redComponent), (fg.greenComponent, bg.greenComponent),
                (fg.blueComponent, bg.blueComponent),
            ]
            for (i, (f, b)) in rgb.enumerated() {
                target[y * output.bytesPerRow + x * 4 + i] = UInt8(
                    (f * a + b * (1 - a)) * 255 + 0.5)
            }
            target[y * output.bytesPerRow + x * 4 + 3] = 255
        }
    }
    return output.cgImage
}

/// One icon at true 1x and 2x pixel size and enlarged without smoothing.
struct MenuBarIconSample: View {
    let label: String
    let tint: NSColor
    let background: NSColor
    private let zoom: CGFloat = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.caption).foregroundStyle(Color(nsColor: tint))
            HStack(alignment: .center, spacing: 16) {
                ForEach([1, 2], id: \.self) { scale in
                    if let cg = menuBarSample(scale: scale, tint: tint, background: background) {
                        VStack(spacing: 4) {
                            // Drawn at 2 device px per point, so one bitmap pixel is one pixel.
                            Image(decorative: cg, scale: 2)
                                .interpolation(.none)
                            Text("\(scale)x true size").font(.system(size: 9))
                                .foregroundStyle(Color(nsColor: tint))
                        }
                        VStack(spacing: 4) {
                            if let big = enlarge(cg, by: Int(zoom) * 2 / scale) {
                                Image(decorative: big, scale: 2)
                            }
                            Text("\(scale)x enlarged").font(.system(size: 9))
                                .foregroundStyle(Color(nsColor: tint))
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(Color(nsColor: background))
    }
}

/// The final icon as the menu bar shows it: dark on light, or light on dark.
struct MenuBarIconPreview: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        MenuBarIconSample(
            label: "Menu bar icon",
            tint: scheme == .dark ? .white : .black,
            background: scheme == .dark
                ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1))
    }
}

/// Repeats every pixel `factor` times in each direction, so no smoothing can touch the result.
func enlarge(_ image: CGImage, by factor: Int) -> CGImage? {
    guard
        let context = CGContext(
            data: nil, width: image.width * factor, height: image.height * factor,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.interpolationQuality = .none
    context.draw(
        image, in: CGRect(x: 0, y: 0, width: image.width * factor, height: image.height * factor))
    return context.makeImage()
}
