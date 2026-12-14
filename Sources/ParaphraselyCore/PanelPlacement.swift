import CoreGraphics

/// Where the panel goes on screen. Pure, so it can be tested without a display.
public enum PanelPlacement {
    /// The space between the anchor and the panel.
    public static let gap: CGFloat = 8
    /// How far the panel's top-left corner sits from the mouse when there is no anchor.
    public static let mouseOffset: CGFloat = 12

    /// The panel's frame. `screens` are visible frames in AppKit global coordinates (origin at
    /// the bottom left, y up). With an anchor the panel sits below it, left-aligned, or above it
    /// when it does not fit below; without one it sits below and right of the mouse. The result is
    /// kept inside the chosen screen, pinned to its top-left corner when larger than the screen.
    public static func frame(
        size: CGSize, anchor: CGRect?, mouse: CGPoint, screens: [CGRect]
    ) -> CGRect {
        let screen = chooseScreen(anchor: anchor, mouse: mouse, screens: screens)
        var origin: CGPoint
        if let anchor {
            origin = CGPoint(x: anchor.minX, y: anchor.minY - gap - size.height)
            if let screen, origin.y < screen.minY {
                origin.y = anchor.maxY + gap
            }
        } else {
            origin = CGPoint(x: mouse.x + mouseOffset, y: mouse.y - mouseOffset - size.height)
        }
        guard let screen else { return CGRect(origin: origin, size: size) }
        origin.x = clamp(origin.x, low: screen.minX, high: screen.maxX - size.width)
        origin.y = clamp(origin.y, low: screen.minY, high: screen.maxY - size.height)
        if size.width > screen.width { origin.x = screen.minX }
        if size.height > screen.height { origin.y = screen.maxY - size.height }
        return CGRect(origin: origin, size: size)
    }

    private static func chooseScreen(
        anchor: CGRect?, mouse: CGPoint, screens: [CGRect]
    ) -> CGRect? {
        if let anchor {
            let centre = CGPoint(x: anchor.midX, y: anchor.midY)
            if let hit = screens.first(where: { $0.contains(centre) }) { return hit }
        }
        if let hit = screens.first(where: { $0.contains(mouse) }) { return hit }
        return screens.first
    }

    private static func clamp(_ value: CGFloat, low: CGFloat, high: CGFloat) -> CGFloat {
        max(low, min(value, high))
    }
}
