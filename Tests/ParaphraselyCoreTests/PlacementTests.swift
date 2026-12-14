import CoreGraphics
import Testing

@testable import ParaphraselyCore

struct PlacementTests {
    private let size = CGSize(width: 400, height: 300)
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    private func place(
        anchor: CGRect?, mouse: CGPoint = CGPoint(x: 700, y: 450), screens: [CGRect]? = nil
    ) -> CGRect {
        PanelPlacement.frame(
            size: size, anchor: anchor, mouse: mouse, screens: screens ?? [screen])
    }

    @Test func belowTheAnchorLeftAligned() {
        let frame = place(anchor: CGRect(x: 200, y: 600, width: 100, height: 20))
        #expect(frame == CGRect(x: 200, y: 600 - 8 - 300, width: 400, height: 300))
        #expect(frame.maxY == 592)
    }

    @Test func flipsAboveWhenItDoesNotFitBelow() {
        let frame = place(anchor: CGRect(x: 200, y: 100, width: 100, height: 20))
        #expect(frame == CGRect(x: 200, y: 128, width: 400, height: 300))
    }

    @Test func clampsAgainstTheRightEdge() {
        let frame = place(anchor: CGRect(x: 1300, y: 600, width: 100, height: 20))
        #expect(frame.maxX == 1440)
        #expect(frame.minX == 1040)
        #expect(frame.minY == 292)
    }

    @Test func clampsAgainstTheTopWhenFlippedAbove() {
        let frame = place(anchor: CGRect(x: 0, y: 150, width: 50, height: 20))
        #expect(frame.minY == 178)
        let high = place(anchor: CGRect(x: 0, y: 700, width: 50, height: 190))
        #expect(high.maxY <= 900)
        #expect(high.minY >= 0)
    }

    @Test func clampsAtTheLeftEdge() {
        let frame = place(
            anchor: CGRect(x: -50, y: 600, width: 50, height: 20),
            screens: [
                CGRect(x: -100, y: 0, width: 1540, height: 900)
            ])
        #expect(frame.minX == -50)
        let outside = place(anchor: CGRect(x: -80, y: 600, width: 10, height: 20))
        #expect(outside.minX == 0)
    }

    @Test func withoutAnchorItSitsBelowRightOfTheMouse() {
        let frame = place(anchor: nil, mouse: CGPoint(x: 500, y: 600))
        #expect(frame.minX == 500 + PanelPlacement.mouseOffset)
        #expect(frame.maxY == 600 - PanelPlacement.mouseOffset)
        #expect(frame.size == size)
    }

    @Test func mouseFallbackIsClamped() {
        let corner = place(anchor: nil, mouse: CGPoint(x: 1430, y: 20))
        #expect(corner.maxX == 1440)
        #expect(corner.minY == 0)
    }

    @Test func secondScreenWithNegativeCoordinates() {
        let left = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        let screens = [screen, left]
        let anchor = CGRect(x: -1000, y: 500, width: 100, height: 20)
        let frame = place(anchor: anchor, screens: screens)
        #expect(frame == CGRect(x: -1000, y: 192, width: 400, height: 300))

        let edge = place(
            anchor: CGRect(x: -30, y: 500, width: 20, height: 20), screens: screens)
        #expect(edge.maxX == 0)
        #expect(left.contains(CGPoint(x: edge.midX, y: edge.midY)))

        let mouse = place(anchor: nil, mouse: CGPoint(x: -1500, y: 400), screens: screens)
        #expect(mouse.minX == -1500 + PanelPlacement.mouseOffset)
        #expect(mouse.maxY == 400 - PanelPlacement.mouseOffset)
    }

    @Test func screenIsChosenByTheAnchorCentreNotTheMouse() {
        let right = CGRect(x: 1440, y: 0, width: 1000, height: 900)
        let frame = place(
            anchor: CGRect(x: 1500, y: 600, width: 100, height: 20),
            mouse: CGPoint(x: 10, y: 10), screens: [screen, right])
        #expect(frame.minX == 1500)
    }

    @Test func largerThanTheScreenPinsToTheTopLeft() {
        let small = CGRect(x: 100, y: 50, width: 300, height: 200)
        let frame = place(
            anchor: CGRect(x: 150, y: 120, width: 10, height: 10), screens: [small])
        #expect(frame.minX == 100)
        #expect(frame.maxY == 250)
    }

    @Test func noScreensStillGivesAFrame() {
        let frame = PanelPlacement.frame(
            size: size, anchor: nil, mouse: CGPoint(x: 10, y: 500), screens: [])
        #expect(frame.size == size)
    }
}
