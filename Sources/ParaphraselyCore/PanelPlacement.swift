import CoreGraphics

/// Where the panel goes on screen. Pure, so it can be tested without a display.
public enum PanelPlacement {
    /// The space between the anchor and the panel.
    public static let gap: CGFloat = 8
    /// How far the panel's top-left corner sits from the mouse when there is no anchor.
    public static let mouseOffset: CGFloat = 12

    /// The panel's starting frame when it never grows beyond `size`. `screens` are visible frames
    /// in AppKit global coordinates (origin at the bottom left, y up). See `PanelLayout` for the
    /// rules.
    public static func frame(
        size: CGSize, anchor: CGRect?, mouse: CGPoint, screens: [CGRect]
    ) -> CGRect {
        PanelLayout(
            size: size, tallest: size.height, anchor: anchor, mouse: mouse, screens: screens
        ).frame
    }

    /// The screen for the first placement: the one holding the anchor's centre, else the one the
    /// anchor overlaps most, else the mouse's, else the first.
    fileprivate static func chooseScreen(
        anchor: CGRect?, mouse: CGPoint, screens: [CGRect]
    ) -> CGRect? {
        if let anchor {
            let centre = CGPoint(x: anchor.midX, y: anchor.midY)
            if let hit = screens.first(where: { $0.contains(centre) }) { return hit }
            var best: (screen: CGRect, area: CGFloat)?
            for screen in screens {
                let area = overlapArea(anchor, screen)
                if area > (best?.area ?? 0) { best = (screen, area) }
            }
            if let best { return best.screen }
        }
        if let hit = screens.first(where: { $0.contains(mouse) }) { return hit }
        return screens.first
    }

    /// The screen a shown panel is on: the one `frame` overlaps most, else the nearest one.
    fileprivate static func screen(holding frame: CGRect, in screens: [CGRect]) -> CGRect? {
        var best: (screen: CGRect, area: CGFloat)?
        for screen in screens {
            let area = overlapArea(frame, screen)
            if area > (best?.area ?? 0) { best = (screen, area) }
        }
        if let best { return best.screen }
        let centre = CGPoint(x: frame.midX, y: frame.midY)
        return screens.min { distance(from: centre, to: $0) < distance(from: centre, to: $1) }
    }

    /// The frame of `size` at `origin`, moved as little as needed to lie inside `screen`. When it
    /// is larger than the screen, its top-left corner is pinned to the screen's.
    fileprivate static func fit(origin: CGPoint, size: CGSize, in screen: CGRect?) -> CGRect {
        guard let screen else { return CGRect(origin: origin, size: size) }
        var origin = origin
        origin.x = clamp(origin.x, low: screen.minX, high: screen.maxX - size.width)
        origin.y = clamp(origin.y, low: screen.minY, high: screen.maxY - size.height)
        if size.width > screen.width { origin.x = screen.minX }
        if size.height > screen.height { origin.y = screen.maxY - size.height }
        return CGRect(origin: origin, size: size)
    }

    private static func overlapArea(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let overlap = a.intersection(b)
        return overlap.isNull ? 0 : overlap.width * overlap.height
    }

    private static func distance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return (dx * dx + dy * dy).squareRoot()
    }

    private static func clamp(_ value: CGFloat, low: CGFloat, high: CGFloat) -> CGFloat {
        max(low, min(value, high))
    }
}

/// Which way a panel grows when its content does.
public enum PanelGrowth: Equatable, Sendable {
    /// The top edge stays put.
    case downward
    /// The bottom edge stays put.
    case upward
}

/// Where a shown panel is and which way it grows. Pure.
///
/// The panel always lies inside one screen's visible frame, pinned to its top-left corner when it
/// is larger. With an anchor it goes below it, left-aligned, when a panel of the `tallest` height
/// fits there; otherwise above it when that fits; otherwise on the side with more room. It grows
/// away from the anchor. Without an anchor it sits below and right of the mouse and grows
/// downward. A panel the person dragged keeps its top-left corner and grows downward.
public struct PanelLayout: Equatable, Sendable {
    /// The frame placement last produced.
    public private(set) var frame: CGRect
    /// The way the panel grows.
    public private(set) var growth: PanelGrowth
    /// The fixed corner: the left edge, and the fixed vertical edge (the top when growing
    /// downward, the bottom when growing upward). Kept apart from `frame` so that a panel moved
    /// by clamping returns to it when it shrinks again.
    private var pin: CGPoint

    /// The initial placement. `tallest` is the greatest height the panel can reach; the side is
    /// chosen for it. A `tallest` below `size.height` counts as `size.height`.
    public init(size: CGSize, tallest: CGFloat, anchor: CGRect?, mouse: CGPoint, screens: [CGRect])
    {
        let screen = PanelPlacement.chooseScreen(anchor: anchor, mouse: mouse, screens: screens)
        var origin: CGPoint
        var growth = PanelGrowth.downward
        if let anchor {
            let height = max(tallest, size.height)
            let belowTop = anchor.minY - PanelPlacement.gap
            let aboveBottom = anchor.maxY + PanelPlacement.gap
            if let screen, belowTop - height < screen.minY {
                let fitsAbove = aboveBottom + height <= screen.maxY
                let moreRoomAbove = screen.maxY - aboveBottom > belowTop - screen.minY
                if fitsAbove || moreRoomAbove { growth = .upward }
            }
            let y = growth == .upward ? aboveBottom : belowTop - size.height
            origin = CGPoint(x: anchor.minX, y: y)
        } else {
            origin = CGPoint(
                x: mouse.x + PanelPlacement.mouseOffset,
                y: mouse.y - PanelPlacement.mouseOffset - size.height)
        }
        let frame = PanelPlacement.fit(origin: origin, size: size, in: screen)
        self.frame = frame
        self.growth = growth
        self.pin = CGPoint(x: frame.minX, y: growth == .upward ? frame.minY : frame.maxY)
    }

    /// The frame for a new content size, which is also stored as `frame`. `current` is where the
    /// window is now. A drag moves the whole window, so it counts as one only when both its
    /// bottom-left corner and its top-left corner are more than a point from where the layout left
    /// them; from then on the panel grows downward from the dragged top-left corner. A window
    /// whose bottom-left or top-left corner is still in place was resized, not dragged, whatever
    /// its size is now: the layout keeps its pin and its growth.
    /// `screens` is read again, as displays can change; the panel is kept inside the visible frame
    /// it overlaps most (the nearest when it overlaps none). Calling it with the current size
    /// makes the frame legal again.
    public mutating func resize(to size: CGSize, current: CGRect, screens: [CGRect]) -> CGRect {
        let leftMoved = abs(current.minX - frame.minX) > 1
        let bottomMoved = abs(current.minY - frame.minY) > 1
        let topMoved = abs(current.maxY - frame.maxY) > 1
        if (leftMoved || bottomMoved) && (leftMoved || topMoved) {
            growth = .downward
            pin = CGPoint(x: current.minX, y: current.maxY)
        }
        let y = growth == .upward ? pin.y : pin.y - size.height
        let screen = PanelPlacement.screen(holding: current, in: screens)
        frame = PanelPlacement.fit(origin: CGPoint(x: pin.x, y: y), size: size, in: screen)
        return frame
    }
}
