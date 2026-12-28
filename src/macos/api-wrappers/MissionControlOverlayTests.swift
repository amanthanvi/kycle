import XCTest

final class MissionControlOverlayTests: XCTestCase {
    private let screen = CGSize(width: 2560, height: 1440)
    private var boundsReads = 0
    private var screenReads = 0

    private func readBounds(_ bounds: CGRect?) -> CGRect? {
        boundsReads += 1
        return bounds
    }

    private func surface(_ layer: Int, _ bounds: CGRect?, owner: String = MissionControlOverlay.windowManagerProcessName) -> MissionControlOverlay.Surface {
        MissionControlOverlay.Surface(ownerName: owner, layer: layer, bounds: readBounds(bounds))
    }

    private func fullScreen(_ layer: Int) -> MissionControlOverlay.Surface {
        surface(layer, CGRect(origin: .zero, size: screen))
    }

    private func gesture(_ surfaces: [MissionControlOverlay.Surface], sizes: [CGSize]? = nil) -> MissionControlOverlay.Gesture {
        MissionControlOverlay.gesture(surfaces) {
            screenReads += 1
            return sizes ?? [screen]
        }
    }

    func testNothingUpIsNoGesture() {
        XCTAssertEqual(gesture([]), .none)
        XCTAssertEqual(gesture([fullScreen(0), fullScreen(MissionControlOverlay.spacesBarLevel)]), .none)
        XCTAssertEqual(boundsReads, 0)
        XCTAssertEqual(screenReads, 0)
    }

    func testFullScreenShieldIsAppExpose() {
        XCTAssertEqual(gesture([fullScreen(MissionControlOverlay.exposeShieldLevel)]), .appExpose)
    }

    func testShieldWithSpacesBarIsMissionControl() {
        let bar = surface(MissionControlOverlay.spacesBarLevel, CGRect(x: 0, y: 0, width: 2560, height: 120))
        let shield = fullScreen(MissionControlOverlay.exposeShieldLevel)
        XCTAssertEqual(gesture([shield, bar]), .missionControl)
        XCTAssertEqual(gesture([bar, fullScreen(MissionControlOverlay.showDesktopOverlayLevel), shield]), .missionControl)
        XCTAssertEqual(boundsReads, 1)
        XCTAssertEqual(screenReads, 2)
    }

    func testShowDesktopOverlayIsShowDesktop() {
        XCTAssertEqual(gesture([fullScreen(MissionControlOverlay.showDesktopOverlayLevel)]), .showDesktop)
        XCTAssertEqual(boundsReads, 0)
        XCTAssertEqual(screenReads, 0)
    }

    func testSmallSurfaceAtShieldLevelIsNotAGesture() {
        let observed = surface(MissionControlOverlay.exposeShieldLevel, CGRect(x: 2823, y: 771, width: 66, height: 82))
        XCTAssertEqual(gesture([observed]), .none)
    }

    func testStageIconsAndShieldShareOneScreenRead() {
        let level = MissionControlOverlay.exposeShieldLevel
        let icons = (0..<3).map { surface(level, CGRect(x: 2823, y: 771 + $0 * 100, width: 66, height: 82)) }
        XCTAssertEqual(gesture(icons + [fullScreen(level)]), .appExpose)
        XCTAssertEqual(boundsReads, 4)
        XCTAssertEqual(screenReads, 1)
    }

    func testEmptyScreenSizesAreReusedOnlyWithinOneGesture() {
        let shield = fullScreen(MissionControlOverlay.exposeShieldLevel)
        XCTAssertEqual(gesture([shield, shield], sizes: []), .none)
        XCTAssertEqual(screenReads, 1)
        XCTAssertEqual(gesture([shield]), .appExpose)
        XCTAssertEqual(screenReads, 2)
    }

    func testShieldMatchesAnyScreenSize() {
        let small = CGSize(width: 1512, height: 982)
        let shield = surface(MissionControlOverlay.exposeShieldLevel, CGRect(x: 2560, y: 0, width: small.width, height: small.height))
        XCTAssertEqual(gesture([shield], sizes: [screen, small]), .appExpose)
    }

    func testOtherOwnersAtShieldLevelAreIgnored() {
        let other = surface(MissionControlOverlay.exposeShieldLevel, CGRect(origin: .zero, size: screen), owner: "SomeApp")
        XCTAssertEqual(gesture([other]), .none)
        XCTAssertEqual(boundsReads, 0)
        XCTAssertEqual(screenReads, 0)
    }

    func testShieldWithoutBoundsIsNotAGesture() {
        let shield = surface(MissionControlOverlay.exposeShieldLevel, nil)
        XCTAssertEqual(gesture([shield]), .none)
        XCTAssertEqual(boundsReads, 1)
        XCTAssertEqual(screenReads, 0)
    }
}
