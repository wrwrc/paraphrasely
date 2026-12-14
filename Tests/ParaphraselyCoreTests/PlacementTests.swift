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

    // MARK: - Growth

    private func size(_ width: CGFloat, _ height: CGFloat) -> CGSize {
        CGSize(width: width, height: height)
    }

    @Test func nearTheDockItSitsAboveForTheTallestSizeAndGrowsUp() {
        let visible = CGRect(x: 0, y: 80, width: 1440, height: 795)
        let anchor = CGRect(x: 200, y: 140, width: 300, height: 18)
        var layout = PanelLayout(
            size: size(460, 120), tallest: 480, anchor: anchor, mouse: .zero, screens: [visible])
        let bottom = anchor.maxY + PanelPlacement.gap
        #expect(layout.growth == .upward)
        #expect(layout.frame == CGRect(x: 200, y: bottom, width: 460, height: 120))
        for height: CGFloat in [300, 480] {
            let frame = layout.resize(
                to: size(460, height), current: layout.frame, screens: [visible])
            #expect(frame.minY == bottom)
            #expect(frame.height == height)
            #expect(visible.contains(frame))
        }
    }

    @Test func placedBelowItKeepsItsTopWhileGrowing() {
        let anchor = CGRect(x: 200, y: 600, width: 100, height: 20)
        var layout = PanelLayout(
            size: size(400, 100), tallest: 300, anchor: anchor, mouse: .zero, screens: [screen])
        #expect(layout.growth == .downward)
        #expect(layout.frame.maxY == 592)
        let grown = layout.resize(to: size(400, 300), current: layout.frame, screens: [screen])
        #expect(grown == CGRect(x: 200, y: 292, width: 400, height: 300))
    }

    @Test func tallestAboveTheStartingHeightIsIgnoredWhenSmaller() {
        let anchor = CGRect(x: 200, y: 100, width: 100, height: 20)
        let layout = PanelLayout(
            size: size(400, 300), tallest: 10, anchor: anchor, mouse: .zero, screens: [screen])
        #expect(layout.frame == CGRect(x: 200, y: 128, width: 400, height: 300))
    }

    @Test func whenNeitherSideFitsTheSideWithMoreRoomWinsThenItIsClamped() {
        let small = CGRect(x: 0, y: 0, width: 1000, height: 600)
        let aboveRoom = CGRect(x: 100, y: 250, width: 50, height: 20)
        var layout = PanelLayout(
            size: size(300, 100), tallest: 500, anchor: aboveRoom, mouse: .zero, screens: [small])
        #expect(layout.growth == .upward)
        #expect(layout.frame.minY == 278)
        let tall = layout.resize(to: size(300, 500), current: layout.frame, screens: [small])
        #expect(tall == CGRect(x: 100, y: 100, width: 300, height: 500))

        let belowRoom = CGRect(x: 100, y: 330, width: 50, height: 20)
        var other = PanelLayout(
            size: size(300, 100), tallest: 500, anchor: belowRoom, mouse: .zero, screens: [small])
        #expect(other.growth == .downward)
        #expect(other.frame.maxY == 322)
        let grown = other.resize(to: size(300, 500), current: other.frame, screens: [small])
        #expect(grown == CGRect(x: 100, y: 0, width: 300, height: 500))
    }

    @Test func shrinkingAfterClampingReturnsToTheOriginalEdge() {
        let small = CGRect(x: 0, y: 0, width: 1000, height: 600)
        let anchor = CGRect(x: 100, y: 250, width: 50, height: 20)
        var layout = PanelLayout(
            size: size(300, 100), tallest: 500, anchor: anchor, mouse: .zero, screens: [small])
        _ = layout.resize(to: size(300, 500), current: layout.frame, screens: [small])
        let back = layout.resize(to: size(300, 200), current: layout.frame, screens: [small])
        #expect(back.minY == 278)
    }

    @Test func aDraggedPanelKeepsItsTopLeftWhileGrowing() {
        let anchor = CGRect(x: 200, y: 600, width: 100, height: 20)
        var layout = PanelLayout(
            size: size(400, 100), tallest: 300, anchor: anchor, mouse: .zero, screens: [screen])
        let dragged = CGRect(x: 500, y: 400, width: 400, height: 100)
        let grown = layout.resize(to: size(400, 300), current: dragged, screens: [screen])
        #expect(grown == CGRect(x: 500, y: 200, width: 400, height: 300))
    }

    @Test func aDraggedPanelThatWouldLeaveTheScreenIsMovedBackInside() {
        let anchor = CGRect(x: 200, y: 600, width: 100, height: 20)
        var layout = PanelLayout(
            size: size(400, 100), tallest: 300, anchor: anchor, mouse: .zero, screens: [screen])
        let dragged = CGRect(x: 1300, y: 20, width: 400, height: 100)
        let grown = layout.resize(to: size(400, 300), current: dragged, screens: [screen])
        #expect(grown == CGRect(x: 1040, y: 0, width: 400, height: 300))
    }

    @Test func aPanelDraggedToAnotherScreenIsKeptInsideThatScreen() {
        let right = CGRect(x: 1440, y: 0, width: 1000, height: 900)
        let screens = [screen, right]
        var layout = PanelLayout(
            size: size(400, 100), tallest: 300,
            anchor: CGRect(x: 200, y: 600, width: 100, height: 20), mouse: .zero, screens: screens)
        let dragged = CGRect(x: 2300, y: 100, width: 400, height: 100)
        let grown = layout.resize(to: size(400, 300), current: dragged, screens: screens)
        #expect(grown == CGRect(x: 2040, y: 0, width: 400, height: 300))
        #expect(right.contains(grown))
    }

    @Test func aWindowResizedWithItsTopLeftKeptIsBroughtBackToTheFixedBottomEdge() {
        let small = CGRect(x: 0, y: 0, width: 1000, height: 600)
        let anchor = CGRect(x: 100, y: 250, width: 50, height: 20)
        var layout = PanelLayout(
            size: size(300, 100), tallest: 500, anchor: anchor, mouse: .zero, screens: [small])
        #expect(layout.growth == .upward)
        let shown = layout.frame
        let resized = CGRect(x: shown.minX, y: shown.maxY - 200, width: 300, height: 200)
        let grown = layout.resize(to: size(300, 200), current: resized, screens: [small])
        #expect(grown == CGRect(x: 100, y: 278, width: 300, height: 200))
        #expect(layout.growth == .upward)
    }

    @Test func aWindowResizedWithItsBottomLeftKeptIsBroughtBackToTheFixedTopEdge() {
        let small = CGRect(x: 0, y: 0, width: 1000, height: 600)
        let anchor = CGRect(x: 100, y: 330, width: 50, height: 20)
        var layout = PanelLayout(
            size: size(300, 100), tallest: 100, anchor: anchor, mouse: .zero, screens: [small])
        #expect(layout.growth == .downward)
        let shown = layout.frame
        let resized = CGRect(x: shown.minX, y: shown.minY, width: 300, height: 200)
        let grown = layout.resize(to: size(300, 200), current: resized, screens: [small])
        #expect(grown == CGRect(x: 100, y: 122, width: 300, height: 200))
        #expect(layout.growth == .downward)
    }

    @Test func movingBothCornersIsStillADrag() {
        let small = CGRect(x: 0, y: 0, width: 1000, height: 600)
        let anchor = CGRect(x: 100, y: 250, width: 50, height: 20)
        var layout = PanelLayout(
            size: size(300, 100), tallest: 500, anchor: anchor, mouse: .zero, screens: [small])
        #expect(layout.growth == .upward)
        let dragged = CGRect(x: 600, y: 400, width: 300, height: 100)
        let grown = layout.resize(to: size(300, 200), current: dragged, screens: [small])
        #expect(layout.growth == .downward)
        #expect(grown == CGRect(x: 600, y: 300, width: 300, height: 200))
    }

    @Test func aNudgeOfAPointIsNotADrag() {
        let small = CGRect(x: 0, y: 0, width: 1000, height: 600)
        let anchor = CGRect(x: 100, y: 250, width: 50, height: 20)
        var layout = PanelLayout(
            size: size(300, 100), tallest: 500, anchor: anchor, mouse: .zero, screens: [small])
        let rounded = layout.frame.offsetBy(dx: 0.5, dy: -0.5)
        let grown = layout.resize(to: size(300, 200), current: rounded, screens: [small])
        #expect(layout.growth == .upward)
        #expect(grown.minY == 278)
    }

    @Test func withoutAnchorItGrowsDownwardFromTheTopLeft() {
        var layout = PanelLayout(
            size: size(400, 100), tallest: 300, anchor: nil, mouse: CGPoint(x: 500, y: 600),
            screens: [screen])
        let grown = layout.resize(to: size(400, 300), current: layout.frame, screens: [screen])
        #expect(grown == CGRect(x: 512, y: 288, width: 400, height: 300))

        var low = PanelLayout(
            size: size(400, 100), tallest: 300, anchor: nil, mouse: CGPoint(x: 500, y: 100),
            screens: [screen])
        #expect(low.frame.minY == 0)
        let clamped = low.resize(to: size(400, 300), current: low.frame, screens: [screen])
        #expect(clamped == CGRect(x: 512, y: 0, width: 400, height: 300))
    }

    @Test func anchorPartlyBehindTheDockPicksItsScreenNotTheMouses() {
        let left = CGRect(x: 0, y: 80, width: 1440, height: 795)
        let right = CGRect(x: 1440, y: 80, width: 1000, height: 795)
        let layout = PanelLayout(
            size: size(400, 100), tallest: 300,
            anchor: CGRect(x: 200, y: 40, width: 300, height: 60),
            mouse: CGPoint(x: 1700, y: 400), screens: [left, right])
        #expect(layout.growth == .upward)
        #expect(layout.frame == CGRect(x: 200, y: 108, width: 400, height: 100))
    }

    @Test func resizeWithoutScreensKeepsTheFixedEdge() {
        var layout = PanelLayout(
            size: size(400, 100), tallest: 300, anchor: nil, mouse: CGPoint(x: 500, y: 600),
            screens: [])
        let grown = layout.resize(to: size(400, 300), current: layout.frame, screens: [])
        #expect(grown.maxY == 588)
        #expect(grown.minX == 512)
    }

    @Test func resizeOffAllScreensUsesTheNearestOne() {
        var layout = PanelLayout(
            size: size(400, 100), tallest: 300, anchor: nil, mouse: CGPoint(x: 500, y: 600),
            screens: [screen])
        let away = CGRect(x: 3000, y: 400, width: 400, height: 100)
        let grown = layout.resize(to: size(400, 300), current: away, screens: [screen])
        #expect(grown == CGRect(x: 1040, y: 200, width: 400, height: 300))
    }
}
