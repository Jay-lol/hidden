//
//  FrameStabilityPoller.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import Foundation

/// Waits, without blocking, until a sampled value stops changing, for at most
/// `cap`. Built for the menu bar after an expand: the icons slide back into
/// place for a moment, and a list read mid-slide leaves some of them out.
///
/// Time is counted as polls times `interval`, never read from a clock, and the
/// wait goes through the injected `after`, so a test drives it step by step.
final class FrameStabilityPoller<Sample: Equatable> {
    let interval: TimeInterval
    let cap: TimeInterval
    /// Two equal samples before anything moved are not trusted until this much
    /// time has passed: the change may simply not have started yet.
    let minimumWait: TimeInterval

    private let sample: () -> Sample
    private let after: (TimeInterval, @escaping () -> Void) -> Void

    init(interval: TimeInterval = 0.05,
         cap: TimeInterval = 1.0,
         minimumWait: TimeInterval = 0.2,
         sample: @escaping () -> Sample,
         after: @escaping (TimeInterval, @escaping () -> Void) -> Void) {
        self.interval = interval
        self.cap = cap
        self.minimumWait = minimumWait
        self.sample = sample
        self.after = after
    }

    /// `baseline` is the sample taken before the change was started. Calls
    /// `completion(true)` at the first poll whose sample equals the previous
    /// one, once the value has moved off `baseline` or `minimumWait` has
    /// passed; `completion(false)` when `cap` runs out first.
    func run(from baseline: Sample, completion: @escaping (_ settled: Bool) -> Void) {
        let maxPolls = Int((cap / interval).rounded(.up))
        var previous = baseline
        var hasMoved = false
        var polls = 0

        func poll() {
            polls += 1
            let current = sample()
            hasMoved = hasMoved || current != baseline
            let elapsed = Double(polls) * interval
            if current == previous && (hasMoved || elapsed >= minimumWait) {
                completion(true)
            } else if polls >= maxPolls {
                completion(false)
            } else {
                previous = current
                after(interval, poll)
            }
        }

        after(interval, poll)
    }
}
