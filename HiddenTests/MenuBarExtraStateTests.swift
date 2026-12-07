import XCTest
@testable import Hidden_Bar

private func makeExtra(x: CGFloat, width: CGFloat = 24, y: CGFloat = 4) -> MenuBarExtraInfo {
    MenuBarExtraInfo(
        element: AXUIElementCreateApplication(0),
        appName: "App",
        appIcon: nil,
        title: nil,
        pid: 0,
        position: CGPoint(x: x, y: y),
        size: CGSize(width: width, height: 24)
    )
}

private func window(x: CGFloat, width: CGFloat, onScreen: Bool, y: CGFloat = 0) -> StatusWindow {
    StatusWindow(frame: CGRect(x: x, y: y, width: width, height: 33), isOnScreen: onScreen)
}

/// Contract: MenuBarExtraClassifier.state says where a menu-bar extra really
/// is: drawn, laid out on the bar but left out by macOS (behind the notch), or
/// parked off the display by Hidden Bar's own collapsed separator. It trusts
/// what the window server reports for the window that hosts the extra, and
/// only falls back to the boundary when no such window is known.
/// Serves: the "Show Notch Items" menu, which used to warn about every icon
/// Hidden Bar itself had hidden and to miss icons macOS left out just right
/// of the notch's safe area.
/// Behaviors covered (9): an on-screen window is visible, an off-screen window
/// on the active display is behind the notch even right of the boundary and
/// even far right of the notch, an off-screen window off the display is
/// parked, the nearest window wins when a parked separator overlaps another
/// bar, the three fallbacks without a host window, and the active display is
/// the one under the rightmost extra.
/// Mock boundary: the window list and the display frames are passed in as
/// values; the numbers are from a MacBook Pro 14-inch on macOS 26.6 with an
/// external display to its left.
final class MenuBarExtraStateTests: XCTestCase {

    private let builtIn = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let external = CGRect(x: -1920, y: -98, width: 1920, height: 1080)
    private let boundary: CGFloat = 848

    // Given an extra whose window the window server reports on screen
    // When asking for its state
    // Then it is visible
    func test_extraWhoseWindowIsOnScreen_isVisible() {
        let state = MenuBarExtraClassifier.state(of: makeExtra(x: 1002), windows: [window(x: 995, width: 38, onScreen: true)],
                                                 activeDisplay: builtIn, boundary: boundary)

        XCTAssertEqual(state, .visible)
    }

    // Given an extra right of the notch's safe-area boundary whose window is not on screen
    // When asking for its state
    // Then it is behind the notch: macOS leaves out more than the safe area says
    func test_extraRightOfTheBoundaryWhoseWindowIsOffScreen_isBehindNotch() {
        let state = MenuBarExtraClassifier.state(of: makeExtra(x: 858, width: 42), windows: [window(x: 859, width: 40, onScreen: false)],
                                                 activeDisplay: builtIn, boundary: boundary)

        XCTAssertEqual(state, .behindNotch, "an icon at 859 is not drawn although the safe area starts at 848")
    }

    // Given an extra far right of the notch whose window is still not on screen
    // When asking for its state
    // Then it is behind the notch: no boundary can tell, only the window server
    func test_extraFarRightOfTheNotchWhoseWindowIsOffScreen_isBehindNotch() {
        let state = MenuBarExtraClassifier.state(of: makeExtra(x: 1086, width: 74), windows: [window(x: 1087, width: 72, onScreen: false)],
                                                 activeDisplay: builtIn, boundary: boundary)

        XCTAssertEqual(state, .behindNotch)
    }

    // Given an extra Hidden Bar's collapsed separator pushed off the display
    // When asking for its state
    // Then it is parked, not behind the notch
    func test_extraPushedOffTheDisplay_isParked() {
        let state = MenuBarExtraClassifier.state(of: makeExtra(x: -2962, width: 42), windows: [window(x: -2961, width: 40, onScreen: false)],
                                                 activeDisplay: builtIn, boundary: boundary)

        XCTAssertEqual(state, .parked, "an icon Hidden Bar hid itself must not be blamed on the notch")
    }

    // Given a parked separator window that stretches across another display's bar
    // When asking for the state of an extra drawn on that bar
    // Then the extra's own window decides, not the separator's
    func test_parkedSeparatorOverlappingTheExtra_nearestWindowDecides() {
        let separator = StatusWindow(frame: CGRect(x: -4315, y: -98, width: 3856, height: 30), isOnScreen: false)
        let own = StatusWindow(frame: CGRect(x: -603, y: -98, width: 40, height: 30), isOnScreen: true)

        let state = MenuBarExtraClassifier.state(of: makeExtra(x: -604, width: 42, y: -94), windows: [separator, own],
                                                 activeDisplay: external, boundary: nil)

        XCTAssertEqual(state, .visible)
    }

    // Given no window hosts the extra and it sits left of the boundary on the active display
    // When asking for its state
    // Then the boundary decides, as before: behind the notch
    func test_noHostWindow_leftOfTheBoundary_isBehindNotch() {
        let state = MenuBarExtraClassifier.state(of: makeExtra(x: 700), windows: [], activeDisplay: builtIn, boundary: boundary)

        XCTAssertEqual(state, .behindNotch)
    }

    // Given no window hosts the extra and it sits off the active display
    // When asking for its state
    // Then it is parked
    func test_noHostWindow_offTheActiveDisplay_isParked() {
        let state = MenuBarExtraClassifier.state(of: makeExtra(x: -2962), windows: [], activeDisplay: builtIn, boundary: boundary)

        XCTAssertEqual(state, .parked)
    }

    // Given no window hosts the extra and the active display has no notch
    // When asking for its state
    // Then it is visible: without a notch nothing is behind one
    func test_noHostWindow_onADisplayWithoutNotch_isVisible() {
        let state = MenuBarExtraClassifier.state(of: makeExtra(x: -604, y: -94), windows: [], activeDisplay: external, boundary: nil)

        XCTAssertEqual(state, .visible)
    }

    // Given extras reported on the external display's menu bar
    // When asking which display is active
    // Then it is the one under the rightmost extra, where the clock always is
    func test_activeDisplay_isTheOneUnderTheRightmostExtra() {
        let extras = [makeExtra(x: -604, y: -94), makeExtra(x: -141, width: 133, y: -94)]

        let display = MenuBarExtraClassifier.activeDisplay(of: extras, displays: [builtIn, external])

        XCTAssertEqual(display, external)
    }
}
