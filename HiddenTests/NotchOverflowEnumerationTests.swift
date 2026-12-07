import XCTest
@testable import Hidden_Bar

/// Contract: NotchOverflowController.collectExtras asks every running app for
/// its menu-bar extras at the same time and returns what they answer in
/// running-app order.
/// Serves: the user who clicks "Show Notch Items" and expects the menu now.
/// Asking one app after another made the menu wait for the sum of every app's
/// latency: about 15 s on a session with ten helpers that never answer.
/// Behaviors covered (2): a slow app does not hold up the next one, and the
/// result keeps running-app order when later apps answer first.
/// Mock boundary: the per-app read is injected, standing in for the live
/// AXUIElement round-trip, which needs a real Accessibility-permitted process.
final class NotchOverflowEnumerationTests: XCTestCase {

    // Given two apps, the first of which answers only once the second has been asked
    // When collecting their extras
    // Then both answer: the walk does not wait for one app before asking the next
    func test_slowApp_doesNotHoldUpTheNextApp() {
        let secondAppWasAsked = DispatchSemaphore(value: 0)

        let extras = NotchOverflowController.collectExtras(count: 2) { index -> [String] in
            if index == 0 {
                let answeredInTime = secondAppWasAsked.wait(timeout: .now() + 2) == .success
                return [answeredInTime ? "first" : "first, after waiting alone"]
            }
            secondAppWasAsked.signal()
            return ["second"]
        }

        XCTAssertEqual(extras, ["first", "second"],
                       "the second app must be asked while the first is still answering, or one hung app stalls the menu")
    }

    // Given three apps where the first one answers last
    // When collecting their extras
    // Then the result is still in running-app order, each app's extras together
    func test_laterAppsAnsweringFirst_keepRunningAppOrder() {
        let extras = NotchOverflowController.collectExtras(count: 3) { index -> [String] in
            if index == 0 { Thread.sleep(forTimeInterval: 0.05) }
            return ["app\(index) left", "app\(index) right"]
        }

        XCTAssertEqual(extras, ["app0 left", "app0 right", "app1 left", "app1 right", "app2 left", "app2 right"],
                       "the menu's order must not depend on which app happened to answer first")
    }
}

/// Contract: FrameStabilityPoller samples a value every `interval` and reports
/// it settled at the first poll whose sample equals the previous one, once the
/// value has moved off the baseline or `minimumWait` has passed. It gives up,
/// reporting not settled, when `cap` runs out. It never schedules a poll after
/// it has reported.
/// Serves: "Show Notch Items" opening promptly on a fast Mac and not reading
/// icons mid-slide on a slow one: it replaces a fixed 0.3 s wait after the bar
/// expands.
/// Behaviors covered (5): settles as soon as two samples match after a move,
/// waits for a change that has not started yet, stops at the cap while the
/// value keeps moving, reports nothing more after it has reported, and does
/// not trust a match that was only the baseline repeated.
/// Mock boundary: the sample and the scheduler are injected; the test steps the
/// polls by hand, so no real time passes and nothing reads the window server.
final class FrameStabilityPollerTests: XCTestCase {

    private final class Harness {
        var pending: [() -> Void] = []
        var delays: [TimeInterval] = []
        var sampleCount = 0
        var results: [Bool] = []

        func makePoller(samples: @escaping (Int) -> Int) -> FrameStabilityPoller<Int> {
            FrameStabilityPoller(
                sample: { [unowned self] in
                    self.sampleCount += 1
                    return samples(self.sampleCount)
                },
                after: { [unowned self] delay, step in
                    self.delays.append(delay)
                    self.pending.append(step)
                })
        }

        func drain() {
            while !pending.isEmpty { pending.removeFirst()() }
        }
    }

    // Given a value that moves once and then stays put
    // When polling from the baseline
    // Then it settles at the second poll, 100 ms in, not at the cap
    func test_valueMovesOnceThenHolds_settlesAtTheSecondPoll() {
        let h = Harness()
        h.makePoller { _ in 5 }.run(from: 0) { h.results.append($0) }
        h.drain()

        XCTAssertEqual(h.results, [true])
        XCTAssertEqual(h.sampleCount, 2, "settled means two matching samples after the move, so the second poll")
        XCTAssertEqual(h.delays.count, 2, "one wait before each poll")
    }

    // Given a value that is still at its baseline, as when the change has not begun
    // When polling
    // Then it does not settle before minimumWait, and settles at 0.2 s (poll 4)
    func test_valueNotMovedYet_waitsForMinimumWaitBeforeSettling() {
        let h = Harness()
        h.makePoller { _ in 0 }.run(from: 0) { h.results.append($0) }
        h.drain()

        XCTAssertEqual(h.results, [true])
        XCTAssertEqual(h.sampleCount, 4, "equal-to-baseline samples count only from 0.2 s, poll 4 at 50 ms each")
    }

    // Given a value that changes at every poll
    // When polling
    // Then it stops at the 1.0 s cap after exactly 20 polls and reports not settled
    func test_valueKeepsMoving_stopsAtTheCap() {
        let h = Harness()
        h.makePoller { $0 }.run(from: 0) { h.results.append($0) }
        h.drain()

        XCTAssertEqual(h.results, [false])
        XCTAssertEqual(h.sampleCount, 20, "1.0 s at 50 ms is 20 polls, never more")
    }

    // Given a value that moves for three polls and then holds
    // When polling
    // Then it settles at poll 4 and schedules nothing after reporting
    func test_valueSettlesLate_reportsOnceAndSchedulesNothingMore() {
        let h = Harness()
        h.makePoller { min($0, 3) }.run(from: 0) { h.results.append($0) }
        h.drain()

        XCTAssertEqual(h.results, [true], "exactly one report")
        XCTAssertEqual(h.sampleCount, 4, "1, 2, 3 move; 3 again matches at poll 4")
        XCTAssertTrue(h.pending.isEmpty, "no poll may be left scheduled after the report")
    }

    // Given a value that moves away from the baseline and straight back
    // When polling
    // Then the first matching pair settles it: a move is a move
    func test_valueMovesAwayAndBack_settlesOnTheNextMatch() {
        let h = Harness()
        h.makePoller { $0 == 1 ? 9 : 0 }.run(from: 0) { h.results.append($0) }
        h.drain()

        XCTAssertEqual(h.results, [true])
        XCTAssertEqual(h.sampleCount, 3, "9 at poll 1, 0 at poll 2, 0 again at poll 3")
    }
}
