# Verification: launched apps are found under a restriction, and clock clicks survive a swap

This PR does two things on the macOS 27 direct build.

1. An app that starts while a restriction is held (Pinned sections with an always-hidden app never allow a fresh whole-bar read) is read on its own at 1 s, 3 s and 10 s after it starts. It lands in the pinned table and the catalog, and `.pinnedSectionsChanged` tells an open Settings › Icons list ([#618](https://github.com/dwarvesf/hidden/issues/618)). XPC services and app extensions, which cannot own a status item, no longer count as launches.
2. A click on the clock that arrives during a hide-list swap or a collapse is held for up to 2 s and replayed when the swap lands, instead of being dropped. Every drop site names its reason with a fixed public log line ([#604](https://github.com/dwarvesf/hidden/issues/604), [#616](https://github.com/dwarvesf/hidden/issues/616)).

All tests run in the `HiddenBarTests` bundle, which has no host app: nothing launches the app, touches the real menu bar, or needs Accessibility. The engine, the clock, the inventory and the catalog hook are driven through fakes and a manual clock.

## Green run

```
Command: xcodebuild test-without-building -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -only-testing:HiddenBarTests CODE_SIGNING_ALLOWED=NO
Exit: 0
Output:
** TEST EXECUTE SUCCEEDED **
passedTests 585, failedTests 0, skippedTests 0, totalTestCount 585 (xcresult summary, after rebasing on develop)
Verdict: PASS
```

New classes in `HiddenBarTests/MenuBarEngineTests.swift`: `LaunchedAppDiscoveryTests` (8 tests) and `ClockClickReplayTests` (9 tests). They cover:

- A launch while the always-hidden section is held: first read empty, second read finds the app. It lands in the table as visible although macOS put the icon far left, the catalog hook gets it, `.pinnedSectionsChanged` is posted with the engine as object, and no read follows once it is found.
- The reads are bounded (three), stop when the app quits, and stop when nothing is held. A known app is not read again.
- With pinned sections off, a launched app is recorded for Settings but stays shown: its far-left position never hides it before the next whole read.
- XPC and `.appex` launches change nothing: zero swaps, zero whole-bar reads, zero targeted reads.
- A table write on a normal read posts once; a read that changes nothing posts nothing.
- A click during a swap is held and replayed when it lands. Several clicks coalesce to the latest. A click waits for the last swap of a chain. A click older than 2 s is dropped as stale. A restriction that goes away drops it. Presentation mode drops it and logs why.
- The monitor names each drop (outside the strip near the clock's screen edge, no clock element, beside the clock, panel already open) and stays silent for clicks far from the clock, in tab strips or title bars. Repeats of one reason are throttled.

Both schemes build clean:

```
Command: xcodebuild build-for-testing -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar App Store" -configuration Debug CODE_SIGNING_ALLOWED=NO
Exit: 0
Output:
** TEST BUILD SUCCEEDED **
Verdict: PASS
```

The same command with `-scheme "Hidden Bar" -configuration Debug-Direct` also ends in `** TEST BUILD SUCCEEDED **`. Warnings compared with a build of `develop` before the change: none new in either scheme (the one warning in `AccessibilityMenuBarInventory.swift` was there before).

## Negative control 1: no targeted read for a launched app

This negative control breaks the one line that schedules the read (`if isNew, let pid {` becomes `if false, let pid {`) and runs `LaunchedAppDiscoveryTests`.

```
Command: bash scripts/negctl.sh "<xcodebuild build-for-testing, then test-without-building -only-testing:HiddenBarTests/LaunchedAppDiscoveryTests>" "sed -i '' 's/if isNew, let pid {/if false, let pid {/' hidden/Features/StatusBar/Engine/NativeVisibilityEngine.swift"
Exit: 65
Output:
** TEST EXECUTE FAILED **
Test case 'LaunchedAppDiscoveryTests.testAKnownAppIsNotReadAgain()' passed
Test case 'LaunchedAppDiscoveryTests.testALaunchedAppIsFoundByATargetedReadWhileTheRestrictionIsHeld()' failed
Test case 'LaunchedAppDiscoveryTests.testAReadThatWritesTheTableTellsTheIconsPane()' passed
Test case 'LaunchedAppDiscoveryTests.testHelperLaunchesChangeNothing()' passed
Test case 'LaunchedAppDiscoveryTests.testOnlyAgentsThatCanOwnAStatusItemAreReported()' passed
Test case 'LaunchedAppDiscoveryTests.testQuitOrAnExpandWithNothingHeldEndsTheReads()' passed
Test case 'LaunchedAppDiscoveryTests.testTheReadsAreBounded()' failed
Test case 'LaunchedAppDiscoveryTests.testWithoutPinnedSectionsALaunchedAppStaysShown()' failed
Verdict: RED, as expected
```

negctl restored the file with `git checkout` and the run after the restore was green (exit 0). The discovery test, the bounded-reads test and the pins-off test fail without the scheduled read; the others do not depend on it.

## Negative control 2: no replay of a held clock click

This negative control stops the engine from keeping the click (`heldClockClick = (location, madeAt ?? clockNow())` becomes `_ = (location, madeAt ?? clockNow())`), so a click during a swap is logged and lost, as before the change. It runs `ClockClickReplayTests`.

```
Command: bash scripts/negctl.sh "<xcodebuild build-for-testing, then test-without-building -only-testing:HiddenBarTests/ClockClickReplayTests>" "sed -i '' 's/            heldClockClick = (location, madeAt ?? clockNow())/            _ = (location, madeAt ?? clockNow())/' hidden/Features/StatusBar/Engine/NativeVisibilityEngine.swift"
Exit: 65
Output:
** TEST EXECUTE FAILED **
Test case 'ClockClickReplayTests.testAClickDuringASwapIsReplayedWhenItLands()' failed
Test case 'ClockClickReplayTests.testAClickHeldWhileTheRestrictionGoesIsDropped()' failed
Test case 'ClockClickReplayTests.testAClickWhilePresentingIsDroppedAndLogged()' passed
Test case 'ClockClickReplayTests.testAStaleClickIsNotReplayed()' failed
Test case 'ClockClickReplayTests.testClicksDuringOneSwapAreCoalesced()' failed
Test case 'ClockClickReplayTests.testEveryNoteHasItsOwnLineAndRepeatsAreThrottled()' passed
Test case 'ClockClickReplayTests.testOnlyTheScreenEdgeTheClockSitsAtCountsAsAimedAtIt()' passed
Test case 'ClockClickReplayTests.testTheClickWaitsForTheLastSwapOfAChain()' failed
Test case 'ClockClickReplayTests.testTheMonitorNamesEveryDrop()' passed
Verdict: RED, as expected
```

negctl restored the file and the run after the restore was green (exit 0).

## Not proven

- The targeted read through Accessibility (`AccessibilityMenuBarInventory.snapshot(pid:)`) and the real clock monitor are not exercised: they need the app running on a Mac with Accessibility, which this change was not allowed to start. The fakes stand in for them.
- Whether a freshly launched app's icon is listed within 10 s on a busy Mac is not measured. If it is not, the next collapse from a fully shown bar reads it, as before.
- An app that starts while nothing is held yet, such as a login item during the launch collapse, schedules no targeted read. The collapse's own read covers it unless that read runs before the icon exists.
- No screenshots: the Icons list gains a row without a new look, and no text or layout changed.
