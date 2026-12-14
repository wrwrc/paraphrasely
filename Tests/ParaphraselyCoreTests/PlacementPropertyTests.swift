import CoreGraphics
import PropertyKit
import Testing

@testable import ParaphraselyCore

/// A panel placement problem: screens, the panel's size, and where the anchor and mouse are.
/// All values are whole numbers, so every sum and comparison below is exact in floating point.
struct PlacementScenario: Sendable {
    var screens: [CGRect]
    var size: CGSize
    var anchor: CGRect?
    var mouse: CGPoint

    /// One to three non-overlapping screens in a row (offset vertically) or a column (offset
    /// horizontally), the first at a possibly negative origin, then a panel that fits in each, an
    /// anchor (absent, on a screen, or anywhere) and a mouse point (on a screen or anywhere).
    static let gen = Gen<PlacementScenario> { g in
        let widths = Gen<Int>.int(in: 800...2560)
        let heights = Gen<Int>.int(in: 600...1600)
        let count = Gen<Int>.int(in: 1...3).generate(using: &g)
        let horizontal = Gen<Bool>.bool.generate(using: &g)
        var origin = (
            x: Gen<Int>.int(in: -3000...3000).generate(using: &g),
            y: Gen<Int>.int(in: -2000...2000).generate(using: &g)
        )
        var screens: [CGRect] = []
        for _ in 0..<count {
            let w = widths.generate(using: &g)
            let h = heights.generate(using: &g)
            screens.append(CGRect(x: origin.x, y: origin.y, width: w, height: h))
            let slack = Gen<Int>.int(in: 0...40).generate(using: &g)
            let offset = Gen<Int>.int(in: -300...300).generate(using: &g)
            if horizontal {
                origin = (origin.x + w + slack, origin.y + offset)
            } else {
                origin = (origin.x + offset, origin.y + h + slack)
            }
        }
        let maxWidth = Int(screens.map(\.width).min()!)
        let maxHeight = Int(screens.map(\.height).min()!)
        let size = CGSize(
            width: Gen<Int>.int(in: 1...maxWidth).generate(using: &g),
            height: Gen<Int>.int(in: 1...maxHeight).generate(using: &g))

        let union = screens.dropFirst().reduce(screens[0]) { $0.union($1) }
        func anywhere(_ g: inout SeededGenerator) -> CGPoint {
            CGPoint(
                x: Gen<Int>.int(in: Int(union.minX) - 1500...Int(union.maxX) + 1500)
                    .generate(using: &g),
                y: Gen<Int>.int(in: Int(union.minY) - 1500...Int(union.maxY) + 1500)
                    .generate(using: &g))
        }
        func onScreen(_ g: inout SeededGenerator) -> CGPoint {
            let screen = Gen<CGRect>.element(of: screens).generate(using: &g)
            // Includes the screen's own edges.
            return CGPoint(
                x: Gen<Int>.int(in: Int(screen.minX)...Int(screen.maxX)).generate(using: &g),
                y: Gen<Int>.int(in: Int(screen.minY)...Int(screen.maxY)).generate(using: &g))
        }
        func point(_ g: inout SeededGenerator) -> CGPoint {
            Gen<Bool>.bool.generate(using: &g) ? onScreen(&g) : anywhere(&g)
        }

        let mouse = point(&g)
        var anchor: CGRect?
        if Gen<Int>.int(in: 0...3).generate(using: &g) > 0 {
            let corner = point(&g)
            anchor = CGRect(
                x: corner.x, y: corner.y,
                width: CGFloat(Gen<Int>.int(in: 0...600).generate(using: &g)),
                height: CGFloat(Gen<Int>.int(in: 0...120).generate(using: &g)))
        }
        return PlacementScenario(screens: screens, size: size, anchor: anchor, mouse: mouse)
    }

    var frame: CGRect {
        PanelPlacement.frame(size: size, anchor: anchor, mouse: mouse, screens: screens)
    }
}

struct PlacementPropertyTests {
    /// For any non-empty set of non-overlapping screens, any panel size that fits in every
    /// screen, any anchor (absent, on a screen, off all screens, at the edges) and any mouse
    /// point, the frame has exactly the panel's size and lies wholly inside one screen.
    @Test func frameIsPanelSizedAndInsideOneScreen() throws {
        try forAll(PlacementScenario.gen) { (s: PlacementScenario) in
            let frame = s.frame
            try ensureEqual(frame.size, s.size, "size")
            try ensure(
                s.screens.contains { $0.contains(frame) }, "frame \(frame) is inside no screen")
        }
    }

    /// With an anchor whose centre is on a screen, if the panel placed below the anchor and
    /// left-aligned (x = anchor.minX, y = anchor.minY - gap - height) is wholly inside that
    /// screen, that is exactly where it goes.
    @Test func belowAndLeftAlignedWhenItFitsWithoutClamping() throws {
        try forAll(PlacementScenario.gen) { (s: PlacementScenario) in
            guard let anchor = s.anchor else { return }
            let centre = CGPoint(x: anchor.midX, y: anchor.midY)
            guard let screen = s.screens.first(where: { $0.contains(centre) }) else { return }
            let wanted = CGRect(
                origin: CGPoint(
                    x: anchor.minX, y: anchor.minY - PanelPlacement.gap - s.size.height),
                size: s.size)
            guard screen.contains(wanted) else { return }
            try ensureEqual(s.frame, wanted, "frame")
        }
    }

    /// Without an anchor, if the mouse is on a screen and the panel placed with its top-left
    /// corner `mouseOffset` right of and below the mouse is wholly inside that screen, that is
    /// exactly where it goes.
    @Test func belowAndRightOfTheMouseWhenThereIsNoAnchorAndItFits() throws {
        try forAll(PlacementScenario.gen) { (s: PlacementScenario) in
            guard s.anchor == nil, let screen = s.screens.first(where: { $0.contains(s.mouse) })
            else { return }
            let wanted = CGRect(
                origin: CGPoint(
                    x: s.mouse.x + PanelPlacement.mouseOffset,
                    y: s.mouse.y - PanelPlacement.mouseOffset - s.size.height),
                size: s.size)
            guard screen.contains(wanted) else { return }
            try ensureEqual(s.frame, wanted, "frame")
        }
    }
}
