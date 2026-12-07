# Verification: Shared Auto-Hide-Safe Menu Bar Height Helper

## Scope
Verified that `StatusBarController.isMouseInMenuBar`, `RevealGestures.ScreenBand.rect`, `AutoCollapsePopupGuard.screenDisplays`, and `PaletteItemPresser.menuBarBands` share `ScreenGeometry.menuBarHeight(windowHeight:defaultThickness:)` so auto-collapse pointer deferral, hover-to-expand, and scroll/click/shake reveal continue working when macOS auto-hides the menu bar (`visibleFrame == frame`).

## Build and Unit Tests (Both Schemes)
Command:
```sh
xcodebuild build-for-testing -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO -quiet
xcodebuild build-for-testing -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar App Store" -configuration Debug CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO -quiet
xcodebuild test-without-building -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -testLanguage en -testRegion US CODE_SIGNING_ALLOWED=NO -only-testing:HiddenBarTests -quiet
xcodebuild test-without-building -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar App Store" -configuration Debug -testLanguage en -testRegion US CODE_SIGNING_ALLOWED=NO -only-testing:HiddenBarTests -quiet
```
Exit: 0
Output:
```text
** TEST EXECUTE SUCCEEDED **
ALL_HIDDENBAR_TESTS_PASSED
```
Verdict: GREEN

## Negative Control
Mutation: replaced `max(frame.maxY - visibleFrame.maxY, safeAreaTop, windowHeight, defaultThickness)` in `ScreenGeometry.menuBarHeight` with `frame.maxY - visibleFrame.maxY` (the pre-fix formula), then ran `StatusMenuAnchorTests` and `RevealGesturesTests` as a negative control.

Command:
```sh
xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -testLanguage en -testRegion US CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO -only-testing:HiddenBarTests/StatusMenuAnchorTests -only-testing:HiddenBarTests/RevealGesturesTests
```
Exit: 65
Output:
```text
** TEST FAILED **
Test case 'StatusMenuAnchorTests.testIsPointInMenuBarDetectsAutoHideTopBandAndRejectsBelowAndFullScreen()' failed
Test case 'StatusMenuAnchorTests.testIsPointInMenuBarRespectsWindowHeightAndNotchUnderAutoHide()' failed
Test case 'RevealGesturesTests.test_autoHide_returnsNonZeroTopBand()' failed
Test case 'RevealGesturesTests.test_autoHideNotch_respectsSafeAreaTop()' failed
```
Verdict: RED

## Restored
Reverted the negative control mutation and re-ran `StatusMenuAnchorTests` and `RevealGesturesTests`.

Exit: 0
Output:
```text
** TEST SUCCEEDED **
Test case 'RevealGesturesTests.test_autoHide_returnsNonZeroTopBand()' passed
Test case 'RevealGesturesTests.test_autoHideNotch_respectsSafeAreaTop()' passed
Test case 'StatusMenuAnchorTests.testIsPointInMenuBarDetectsAutoHideTopBandAndRejectsBelowAndFullScreen()' passed
Test case 'StatusMenuAnchorTests.testIsPointInMenuBarRespectsWindowHeightAndNotchUnderAutoHide()' passed
```
Verdict: GREEN

## Negative Control (Full-Screen Space Separation)
Mutation: removed `guard gap >= 1 || isMenuBarAutoHidden else { return 0 }` in `ScreenGeometry.menuBarHeight` so full-screen spaces (`visibleFrame == frame`, `isMenuBarAutoHidden == false`) got a phantom band, then ran `StatusMenuAnchorTests`, `RevealGesturesTests`, and `RevealControllerTests`.

Exit: 65
Output:
```text
** TEST FAILED **
Test case 'StatusMenuAnchorTests.testIsPointInMenuBarDetectsAutoHideTopBandAndRejectsBelowAndFullScreen()' failed
Test case 'StatusMenuAnchorTests.testMenuBarHeightTakesTheLargestSignal()' failed
Test case 'RevealGesturesTests.test_fullScreen_hasNoBand()' failed
Test case 'RevealControllerTests.test_shakeOutsideBand_doesNothing()' failed
```
Verdict: RED

Restored: `** TEST SUCCEEDED **` (Exit: 0, Verdict: GREEN).
