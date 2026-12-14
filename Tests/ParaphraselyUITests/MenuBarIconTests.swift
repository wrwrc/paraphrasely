import AppKit
import Testing

@testable import ParaphraselyUI

@MainActor
struct MenuBarIconTests {
    private static func raster(scale: Int) throws -> NSBitmapImageRep {
        try #require(MenuBarIcon.raster(scale: scale))
    }

    private static func alpha(_ rep: NSBitmapImageRep, x: Int, y: Int) -> Int {
        Int(rep.bitmapData![y * rep.bytesPerRow + x * 4 + 3])
    }

    @Test func isATemplateOfTheIntendedSize() {
        let image = MenuBarIcon.makeImage()
        #expect(image.isTemplate)
        #expect(image.size == MenuBarIcon.canvasSize)
        #expect(image.size.height <= 22)
        #expect(image.accessibilityDescription == "Paraphrasely")
    }

    @Test(arguments: [1, 2])
    func drawsWithoutTouchingTheCanvasEdge(scale: Int) throws {
        let rep = try Self.raster(scale: scale)
        var opaque = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                let a = Self.alpha(rep, x: x, y: y)
                if a > 0 { opaque += 1 }
                if a > 0 && (x == 0 || y == 0 || x == rep.pixelsWide - 1 || y == rep.pixelsHigh - 1)
                {
                    Issue.record("pixel (\(x), \(y)) touches the edge at \(scale)x")
                }
            }
        }
        #expect(opaque > 0)
    }

    @Test(arguments: [1, 2])
    func stemsAreSeparateRunsWithAClearGap(scale: Int) throws {
        let rep = try Self.raster(scale: scale)
        let row = Int(MenuBarIcon.stemRow * CGFloat(scale))
        let solid = 230
        var runs: [Range<Int>] = []
        var start: Int?
        for x in 0..<rep.pixelsWide {
            let isSolid = Self.alpha(rep, x: x, y: row) >= solid
            if isSolid, start == nil { start = x }
            if !isSolid, let s = start {
                runs.append(s..<x)
                start = nil
            }
        }
        if let s = start { runs.append(s..<rep.pixelsWide) }
        #expect(runs.count == 2, "solid runs on the stem row at \(scale)x: \(runs)")
        guard runs.count == 2 else { return }
        for x in runs[0].upperBound..<runs[1].lowerBound {
            #expect(Self.alpha(rep, x: x, y: row) == 0, "pixel \(x) between the stems is not clear")
        }
        let gap = Int(MenuBarIcon.gapWidth) * scale
        #expect(runs[1].lowerBound - runs[0].upperBound == gap)
        #expect(runs[0].count == Int(MenuBarIcon.stemWidth) * scale)
    }
}
