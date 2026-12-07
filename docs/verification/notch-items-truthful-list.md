# Verification: "Show Notch Items" lists only what the notch hides

This PR makes the list hold only the icons macOS left out for the notch (live checks and screenshots: `notch-items-list/results.md`). When the bar is collapsed it expands first. The wait before reading the icons is no longer a fixed 0.3 s: `FrameStabilityPoller` samples the status item windows every 50 ms and lists once two samples match, for at most 1.0 s.

## Green runs

The poller and its five tests were compiled into a bare xctest bundle (no app host, so nothing launches) and run. The bundle holds `hidden/Features/NotchOverflow/FrameStabilityPoller.swift` and the `FrameStabilityPollerTests` class from `HiddenTests/NotchOverflowEnumerationTests.swift`, both unchanged.

```
Command: xcrun xctest <bare bundle of FrameStabilityPoller.swift + FrameStabilityPollerTests>
Exit: 0
Output:
pass  test_valueKeepsMoving_stopsAtTheCap
pass  test_valueMovesAwayAndBack_settlesOnTheNextMatch
pass  test_valueMovesOnceThenHolds_settlesAtTheSecondPoll
pass  test_valueNotMovedYet_waitsForMinimumWaitBeforeSettling
pass  test_valueSettlesLate_reportsOnceAndSchedulesNothingMore
Executed 5 tests, with 0 failures (0 unexpected)
Verdict: PASS
```

Both schemes compile, tests included (compile only, no test ran in the app host):

```
Command: xcodebuild build-for-testing -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct CODE_SIGNING_ALLOWED=NO
Exit: 0
Output:
** TEST BUILD SUCCEEDED **
Verdict: PASS
```

```
Command: xcodebuild build-for-testing -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar App Store" -configuration Debug CODE_SIGNING_ALLOWED=NO
Exit: 0
Output:
** TEST BUILD SUCCEEDED **
Verdict: PASS
```

No warning comes from a file this PR touches. The warnings in the logs are older ones: `AccessibilityMenuBarInventory.swift:53`, `HBNativeVisibilityShim.m:31`, and the XCTest deployment-target linker notes.

## Negative control

Two things were broken in `FrameStabilityPoller.swift` at once: the guard that ignores a match before anything moved, and the poll cap (one extra poll allowed). Run through `bash scripts/negctl.sh`:

```
Command: xcrun xctest <the same bare bundle>
Exit: 1
Output:
test_valueKeepsMoving_stopsAtTheCap: XCTAssertEqual failed: ("21") is not equal to ("20") - 1.0 s at 50 ms is 20 polls, never more
test_valueNotMovedYet_waitsForMinimumWaitBeforeSettling: XCTAssertEqual failed: ("1") is not equal to ("4") - equal-to-baseline samples count only from 0.2 s, poll 4 at 50 ms each
Executed 5 tests, with 2 failures (0 unexpected)
Verdict: RED, as expected
```

After the restore the same command exits 0 with 5 tests passed, as in the green run above.

## Not proven

- The app-hosted suite (`scripts/test.sh`) was not run on this machine: both test targets launch the app. CI runs it for both schemes.
- Live timing was not re-measured on a notched Mac after this change. The 0.49 s figure in `notch-items-list/results.md` was measured with the fixed 0.3 s wait. On a fast Mac the list should now open sooner, because it no longer waits out a fixed delay once the icons stop moving; that is unmeasured.
- Whether the status item windows reach a stable frame within 1.0 s on a slow Mac. When they do not, the list opens at 1.0 s with what is drawn then.
