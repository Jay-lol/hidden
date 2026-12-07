import XCTest
@testable import Hidden_Bar

private func makeExtra(appName: String, x: CGFloat, title: String? = nil) -> MenuBarExtraInfo {
    MenuBarExtraInfo(
        element: AXUIElementCreateApplication(0),
        appName: appName,
        appIcon: nil,
        title: title,
        pid: 0,
        position: CGPoint(x: x, y: 0),
        size: CGSize(width: 22, height: 22)
    )
}

// The window that hosts an extra made by makeExtra at `x`.
private func window(x: CGFloat, onScreen: Bool) -> StatusWindow {
    StatusWindow(frame: CGRect(x: x - 8, y: 0, width: 38, height: 33), isOnScreen: onScreen)
}

/// Contract: NotchOverflowController.buildOverflowMenu must render a
/// correct, inspectable NSMenu from fetched extras. NSMenu/NSMenuItem
/// construction runs headlessly (no window needed), so this is unit-testable
/// despite living in an AppKit-heavy controller.
/// Serves: the user browsing the overflow menu to find and reach an icon
/// that macOS silently dropped behind the notch.
/// Behaviors covered (10): empty state when nothing is found, the header
/// counts only the extras behind the notch and shows zero when there are
/// none, a visible extra is not listed (it can be clicked where it is), the
/// header renders at full-contrast label color, an extra with an empty title
/// falls back to the app name, a listed extra is a plain row with no warning
/// mark, an extra Hidden Bar parked itself is not listed, an extra macOS left
/// out right of the boundary is listed, and when no extra is drawn at all
/// (the menu bar is not showing) the boundary decides instead.
/// Mock boundary: extras, boundary, status windows and display frames are
/// injected directly, bypassing the live AXUIElement enumeration
/// (getAllMenuBarExtras) and the live window list. Injecting extras alone
/// leaves the windows empty, so the boundary decides.
final class NotchOverflowMenuBuilderTests: XCTestCase {

    private var controller: NotchOverflowController!
    private let builtIn = CGRect(x: 0, y: 0, width: 1512, height: 982)

    override func setUp() {
        super.setUp()
        controller = NotchOverflowController()
    }

    private func rows(of menu: NSMenu) -> [NSMenuItem] {
        menu.items.filter { $0.representedObject is MenuBarExtraInfo }
    }

    private func header(of menu: NSMenu) -> NSMenuItem? {
        menu.items.first { $0.title.contains("Hidden Behind Notch") }
    }

    // Given no extras were found
    // When building the overflow menu
    // Then it shows a single disabled empty-state item
    func test_noExtrasFound_showsDisabledEmptyStateItem() {
        let menu = controller.buildOverflowMenu(extras: [], boundary: 500)

        let emptyStateItem = menu.items.first { $0.title.contains("No items found") }
        XCTAssertNotNil(emptyStateItem, "an empty result must surface a message explaining why, not a blank menu")
        XCTAssertEqual(emptyStateItem?.isEnabled, false, "the empty-state message is informational, not actionable")
    }

    // Given a mix of hidden and visible extras
    // When building the overflow menu
    // Then the header counts the hidden ones and only they are listed
    func test_mixOfHiddenAndVisibleExtras_listsOnlyTheHiddenOnes() {
        let extras = [
            makeExtra(appName: "Hidden1", x: 100),
            makeExtra(appName: "Hidden2", x: 150),
            makeExtra(appName: "Visible1", x: 900),
        ]

        let menu = controller.buildOverflowMenu(extras: extras, boundary: 500)

        XCTAssertEqual(header(of: menu)?.title.contains("2"), true, "two hidden extras must be reflected in the header count")
        XCTAssertEqual(rows(of: menu).map(\.title), ["Hidden2", "Hidden1"],
                       "an extra that is drawn can be clicked where it is; listing it here only buries the hidden ones")
    }

    // Given extras were found and none is behind the notch
    // When building the overflow menu
    // Then the header says zero, with no rows and no permission hint
    func test_noExtraBehindNotch_headerShowsZero() {
        let menu = controller.buildOverflowMenu(extras: [makeExtra(appName: "Visible1", x: 900)], boundary: 500)

        XCTAssertEqual(header(of: menu)?.title.contains("0"), true, "the user must see that nothing is hidden, not an empty menu")
        XCTAssertTrue(rows(of: menu).isEmpty)
        XCTAssertNil(menu.items.first { $0.title.contains("No items found") }, "extras were read, so Accessibility is not the problem")
    }

    // Given the header
    // When it's rendered
    // Then it uses full-contrast labelColor, not secondaryLabelColor or
    // AppKit's default dimmed disabled-item style, since the dim style read
    // poorly against a dark selection highlight
    func test_sectionHeaders_useFullContrastLabelColor_notDimmed() {
        let extras = [makeExtra(appName: "HiddenApp", x: 100)]

        let menu = controller.buildOverflowMenu(extras: extras, boundary: 500)

        let color = header(of: menu)?.attributedTitle?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertEqual(color, NSColor.labelColor, "a section header must use the normal full-contrast label color")
    }

    // Given an extra with an empty AX title
    // When building its menu item
    // Then the item falls back to the app's name
    func test_extraWithEmptyTitle_fallsBackToAppName() {
        let extras = [makeExtra(appName: "FallbackApp", x: 100, title: "")]

        let menu = controller.buildOverflowMenu(extras: extras, boundary: 500)

        XCTAssertEqual(rows(of: menu).first?.title, "FallbackApp", "an empty AX title must fall back to the owning app's name")
    }

    // Given an extra behind the notch
    // When building its menu item
    // Then it is a plain row: every row here is hidden, which the header
    // says, and a warning mark on a row the user is meant to click read as an
    // error
    func test_hiddenExtra_isAPlainRow_withoutWarningMark() {
        let extras = [makeExtra(appName: "HiddenApp", x: 100)]

        let menu = controller.buildOverflowMenu(extras: extras, boundary: 500)

        let item = rows(of: menu).first
        XCTAssertEqual(item?.title, "HiddenApp")
        XCTAssertNil(item?.attributedTitle, "no warning glyph and no bold weight on a row that works")
    }

    // Given extras Hidden Bar's collapsed separator pushed off the display
    // When building the overflow menu
    // Then they are not listed: the notch did not hide them
    func test_extrasParkedByHiddenBar_areNotListed() {
        let extras = [makeExtra(appName: "Parked", x: -2962), makeExtra(appName: "Clock", x: 1373)]
        let windows = [window(x: -2962, onScreen: false), window(x: 1373, onScreen: true)]

        let menu = controller.buildOverflowMenu(extras: extras, boundary: 848, windows: windows, displays: [builtIn])

        XCTAssertTrue(rows(of: menu).isEmpty, "an icon Hidden Bar hid itself must not show up as lost behind the notch")
        XCTAssertEqual(header(of: menu)?.title.contains("0"), true)
    }

    // Given an extra right of the safe-area boundary that macOS still left out
    // When building the overflow menu
    // Then it is listed
    func test_extraLeftOutRightOfTheBoundary_isListed() {
        let extras = [makeExtra(appName: "LeftOut", x: 858), makeExtra(appName: "Clock", x: 1373)]
        let windows = [window(x: 858, onScreen: false), window(x: 1373, onScreen: true)]

        let menu = controller.buildOverflowMenu(extras: extras, boundary: 848, windows: windows, displays: [builtIn])

        XCTAssertEqual(rows(of: menu).map(\.title), ["LeftOut"], "the window server, not the boundary, says what is drawn")
    }

    // Given no extra at all is drawn (a full-screen Space with the menu bar away)
    // When building the overflow menu
    // Then the boundary decides, instead of calling every icon hidden
    func test_noExtraDrawnAtAll_fallsBackToTheBoundary() {
        let extras = [makeExtra(appName: "LeftOfBoundary", x: 700), makeExtra(appName: "Clock", x: 1373)]
        let windows = [window(x: 700, onScreen: false), window(x: 1373, onScreen: false)]

        let menu = controller.buildOverflowMenu(extras: extras, boundary: 848, windows: windows, displays: [builtIn])

        XCTAssertEqual(rows(of: menu).map(\.title), ["LeftOfBoundary"],
                       "with the whole menu bar off screen the window server says nothing about the notch")
    }
}
