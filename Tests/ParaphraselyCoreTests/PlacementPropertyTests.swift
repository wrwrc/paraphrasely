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

/// A panel that is placed and then resized several times, perhaps after being dragged. Whole
/// numbers throughout.
struct GrowthScenario: Sendable {
    var base: PlacementScenario
    /// At least the starting height, at most the shortest screen's height.
    var tallest: CGFloat
    /// The sizes to resize to, one to eight, each no larger than the smallest screen.
    var sizes: [CGSize]
    /// Before the resize at `index`, the person drags the panel so its origin is `origin`.
    var drag: (index: Int, origin: CGPoint)?

    static let gen = Gen<GrowthScenario> { g in
        let base = PlacementScenario.gen.generate(using: &g)
        let maxWidth = Int(base.screens.map(\.width).min()!)
        let maxHeight = Int(base.screens.map(\.height).min()!)
        let tallest = Gen<Int>.int(in: Int(base.size.height)...maxHeight).generate(using: &g)
        let count = Gen<Int>.int(in: 1...8).generate(using: &g)
        let sizes = (0..<count).map { _ in
            CGSize(
                width: Gen<Int>.int(in: 1...maxWidth).generate(using: &g),
                height: Gen<Int>.int(in: 1...maxHeight).generate(using: &g))
        }
        var drag: (index: Int, origin: CGPoint)?
        if Gen<Bool>.bool.generate(using: &g) {
            let union = base.screens.dropFirst().reduce(base.screens[0]) { $0.union($1) }
            drag = (
                Gen<Int>.int(in: 0...(count - 1)).generate(using: &g),
                CGPoint(
                    x: Gen<Int>.int(in: Int(union.minX) - 1500...Int(union.maxX) + 1500)
                        .generate(using: &g),
                    y: Gen<Int>.int(in: Int(union.minY) - 1500...Int(union.maxY) + 1500)
                        .generate(using: &g))
            )
        }
        return GrowthScenario(base: base, tallest: CGFloat(tallest), sizes: sizes, drag: drag)
    }

    /// One resize: where the window was, what it was asked to become, and what it became.
    struct Step {
        var current: CGRect
        var size: CGSize
        var result: CGRect
        var dragged: Bool
    }

    var layout: PanelLayout {
        PanelLayout(
            size: base.size, tallest: tallest, anchor: base.anchor, mouse: base.mouse,
            screens: base.screens)
    }

    /// Runs the sizes in order, with `current` the previous frame, or the dragged one.
    func run(layout: inout PanelLayout) -> [Step] {
        var steps: [Step] = []
        for (index, size) in sizes.enumerated() {
            var current = layout.frame
            var dragged = false
            if let drag, drag.index == index {
                current = CGRect(origin: drag.origin, size: current.size)
                dragged =
                    abs(current.minX - layout.frame.minX) > 1
                    || abs(current.minY - layout.frame.minY) > 1
            }
            let result = layout.resize(to: size, current: current, screens: base.screens)
            steps.append(Step(current: current, size: size, result: result, dragged: dragged))
        }
        return steps
    }
}

/// The screen that `frame` overlaps most, else the nearest, written out independently.
private func screenHolding(_ frame: CGRect, in screens: [CGRect]) -> CGRect {
    func area(_ s: CGRect) -> CGFloat {
        let o = frame.intersection(s)
        return o.isNull ? 0 : o.width * o.height
    }
    var best = screens[0]
    for s in screens where area(s) > area(best) { best = s }
    if area(best) > 0 { return best }
    func distance(_ s: CGRect) -> CGFloat {
        let dx = max(s.minX - frame.midX, 0, frame.midX - s.maxX)
        let dy = max(s.minY - frame.midY, 0, frame.midY - s.maxY)
        return (dx * dx + dy * dy).squareRoot()
    }
    return screens.min { distance($0) < distance($1) }!
}

struct PlacementGrowthPropertyTests {
    /// Whatever the screens, anchor, mouse, sizes and drags, every frame produced, the first and
    /// after each resize, has the requested size and lies wholly inside one screen.
    @Test func everyFrameIsPanelSizedAndInsideOneScreen() throws {
        try forAll(GrowthScenario.gen) { (s: GrowthScenario) in
            var layout = s.layout
            try ensureEqual(layout.frame.size, s.base.size, "initial size")
            try ensure(
                s.base.screens.contains { $0.contains(layout.frame) },
                "initial \(layout.frame) is inside no screen")
            for step in s.run(layout: &layout) {
                try ensureEqual(step.result.size, step.size, "size")
                try ensure(
                    s.base.screens.contains { $0.contains(step.result) },
                    "\(step.result) is inside no screen")
            }
        }
    }

    /// With no drag, the panel keeps the edge it was first placed at, the bottom when growing
    /// upward and the top when growing downward, for every size that fits there: that is, whose
    /// frame at that edge, still at the initial left edge, lies inside the screen the previous
    /// frame is on.
    @Test func theFixedEdgeStaysWhileTheSizeFitsThere() throws {
        try forAll(GrowthScenario.gen) { (s: GrowthScenario) in
            var scenario = s
            scenario.drag = nil
            var layout = scenario.layout
            let first = layout.frame
            let growth = layout.growth
            for step in scenario.run(layout: &layout) {
                let y = growth == .upward ? first.minY : first.maxY - step.size.height
                let wanted = CGRect(origin: CGPoint(x: first.minX, y: y), size: step.size)
                try ensureEqual(layout.growth, growth, "growth")
                if screenHolding(step.current, in: s.base.screens).contains(wanted) {
                    try ensureEqual(step.result, wanted, "frame at the fixed edge")
                    try ensureEqual(
                        growth == .upward ? step.result.minY : step.result.maxY,
                        growth == .upward ? first.minY : first.maxY, "edge")
                }
            }
        }
    }

    /// With an anchor whose centre is on a screen, a `tallest`-high panel that fits below goes
    /// below, growing downward, with its top at `anchor.minY - gap` unless clamped; one that
    /// does not fit below but fits above goes above, growing upward, with its bottom at
    /// `anchor.maxY + gap` unless clamped.
    @Test func theSideIsChosenForTheTallestHeight() throws {
        try forAll(GrowthScenario.gen) { (s: GrowthScenario) in
            guard let anchor = s.base.anchor else { return }
            let centre = CGPoint(x: anchor.midX, y: anchor.midY)
            guard let screen = s.base.screens.first(where: { $0.contains(centre) }) else {
                return
            }
            let layout = s.layout
            let size = s.base.size
            let belowTop = anchor.minY - PanelPlacement.gap
            let aboveBottom = anchor.maxY + PanelPlacement.gap
            if belowTop - s.tallest >= screen.minY {
                try ensureEqual(layout.growth, .downward, "growth below")
                let wanted = CGRect(
                    origin: CGPoint(x: anchor.minX, y: belowTop - size.height), size: size)
                if screen.contains(wanted) { try ensureEqual(layout.frame, wanted, "below") }
            } else if aboveBottom + s.tallest <= screen.maxY {
                try ensureEqual(layout.growth, .upward, "growth above")
                let wanted = CGRect(origin: CGPoint(x: anchor.minX, y: aboveBottom), size: size)
                if screen.contains(wanted) { try ensureEqual(layout.frame, wanted, "above") }
            }
        }
    }

    /// After a drag, the resize keeps the dragged top-left corner exactly when the resized frame
    /// at that corner lies inside the screen the dragged frame overlaps most.
    @Test func aDraggedPanelKeepsItsTopLeftWhenItFits() throws {
        try forAll(GrowthScenario.gen) { (s: GrowthScenario) in
            var layout = s.layout
            for step in s.run(layout: &layout) where step.dragged {
                let wanted = CGRect(
                    x: step.current.minX, y: step.current.maxY - step.size.height,
                    width: step.size.width, height: step.size.height)
                if screenHolding(step.current, in: s.base.screens).contains(wanted) {
                    try ensureEqual(step.result, wanted, "frame at the dragged top-left")
                }
            }
        }
    }
}
