//
//  NotchOverflowController.swift
//  Hidden Bar
//
//  Created by Nadir on 2026/03/30.
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit
import ApplicationServices

// MARK: - Menu Bar Extra Info

struct MenuBarExtraInfo {
  let element: AXUIElement
  let appName: String
  let appIcon: NSImage?
  let title: String?
  let pid: pid_t
  let position: CGPoint
  let size: CGSize
}

// MARK: - Notch Geometry

/// Pure geometry: where the notch is and which X coordinates on the menu-bar
/// row it makes unreachable. Kept free of NSScreen/AppKit calls so it can be
/// unit-tested with synthetic screen values instead of live hardware.
struct NotchBoundary: Equatable {
  let hasNotch: Bool
  /// The leftmost X, in screen coordinates, at which a status item is
  /// guaranteed clear of the notch. Items positioned left of this are
  /// either under the notch or squeezed off past its left edge.
  let overflowThresholdX: CGFloat
}

enum NotchGeometry {
  // Matches the pre-fix behavior's default (half of a common 1728pt-wide
  // screen) so a screen that unexpectedly can't report safeAreaInsets still
  // gets a sane threshold instead of 0.
  static let fallbackThresholdX: CGFloat = 972

  /// - Parameters:
  ///   - screenFrame: the candidate screen's full frame (`NSScreen.frame`).
  ///   - safeAreaInsetsTop: `NSScreen.safeAreaInsets.top`; > 0 on notched Macs.
  ///   - auxiliaryTopRightAreaMinX: `NSScreen.auxiliaryTopRightArea?.minX`,
  ///     Apple's own safe-rect boundary for content right of the notch.
  static func computeBoundary(
    screenFrame: CGRect,
    safeAreaInsetsTop: CGFloat,
    auxiliaryTopRightAreaMinX: CGFloat?
  ) -> NotchBoundary {
    let hasNotch = safeAreaInsetsTop > 0
    guard hasNotch, let thresholdX = auxiliaryTopRightAreaMinX else {
      return NotchBoundary(hasNotch: hasNotch, overflowThresholdX: fallbackThresholdX)
    }
    return NotchBoundary(hasNotch: true, overflowThresholdX: thresholdX)
  }
}

// MARK: - Extras Classification

/// Pure classification of already-fetched extras against a boundary. Split
/// from AX enumeration so the sorting/filtering rules are testable without
/// a live Accessibility permission or other running apps.
enum MenuBarExtraClassifier {
  /// `hidden` holds the extras behind the notch. An extra Hidden Bar parked
  /// off the display is in neither bucket. Without `windows` the boundary
  /// alone decides.
  static func classify(
    _ extras: [MenuBarExtraInfo],
    boundary: CGFloat?,
    windows: [StatusWindow] = [],
    displays: [CGRect] = []
  ) -> (hidden: [MenuBarExtraInfo], visible: [MenuBarExtraInfo]) {
    let renderable = extras.filter { $0.size.width > 0 && $0.size.height > 0 }
    let display = activeDisplay(of: renderable, displays: displays)
    func states(_ windows: [StatusWindow]) -> [MenuBarExtraState] {
      renderable.map { state(of: $0, windows: windows, activeDisplay: display, boundary: boundary) }
    }
    var all = states(windows)
    // With the whole menu bar away (a full-screen Space) no window is on
    // screen, which says nothing about the notch: the boundary decides.
    if !windows.isEmpty && !all.contains(.visible) { all = states([]) }
    func bucket(_ wanted: MenuBarExtraState) -> [MenuBarExtraInfo] {
      zip(renderable, all).filter { $0.1 == wanted }.map(\.0).sorted { $0.position.x > $1.position.x }
    }
    return (bucket(.behindNotch), bucket(.visible))
  }
}

// MARK: - Extra State

// One menu-bar item window as the window server reports it. Frames use global
// display coordinates (origin at the primary display's top-left, y grows
// downward), the same as Accessibility frames.
struct StatusWindow: Equatable {
  let frame: CGRect
  // kCGWindowIsOnscreen. macOS keeps laying out the items it leaves out for
  // the notch, further and further left, with this false.
  let isOnScreen: Bool
}

enum MenuBarExtraState: Equatable {
  case visible
  // Laid out on the menu bar, but macOS does not draw it.
  case behindNotch
  // Pushed off the display by Hidden Bar's own collapsed separator.
  case parked
}

extension MenuBarExtraClassifier {
  /// Where the extra really is. The window server knows which items macOS
  /// draws; no boundary does. Measured on a MacBook Pro 14-inch, macOS 26.6:
  /// the notch's safe area starts at x = 848, yet icons at 859 to 867 were
  /// left out, and with a Live Activity showing so were icons at 1055 and 1087.
  ///
  /// - Parameters:
  ///   - windows: every menu-bar item window, drawn or not.
  ///   - activeDisplay: frame of the display whose menu bar the extras are on,
  ///     nil when unknown.
  ///   - boundary: x left of which an extra counts as behind the notch when no
  ///     window hosts it (macOS 27 has no per-item windows); nil on a display
  ///     without a notch.
  static func state(of extra: MenuBarExtraInfo, windows: [StatusWindow], activeDisplay: CGRect?, boundary: CGFloat?) -> MenuBarExtraState {
    let centre = CGPoint(x: extra.position.x + extra.size.width / 2, y: extra.position.y + extra.size.height / 2)
    // A parked separator is thousands of points wide and can lie across
    // another display's bar, so several windows may contain the point.
    let host = windows.filter { $0.frame.contains(centre) }
      .min { abs($0.frame.midX - centre.x) < abs($1.frame.midX - centre.x) }
    guard let host else {
      if let activeDisplay, !activeDisplay.contains(centre) { return .parked }
      guard let boundary else { return .visible }
      return extra.position.x < boundary ? .behindNotch : .visible
    }
    if host.isOnScreen { return .visible }
    guard let activeDisplay else { return .behindNotch }
    return activeDisplay.contains(CGPoint(x: host.frame.midX, y: host.frame.midY)) ? .behindNotch : .parked
  }

  /// The display whose menu bar the extras are on: the one under the rightmost
  /// extra. Accessibility reports each item once, on the live menu bar, and
  /// the right end of a menu bar is never parked or left out.
  static func activeDisplay(of extras: [MenuBarExtraInfo], displays: [CGRect]) -> CGRect? {
    guard let rightmost = extras.max(by: { $0.position.x < $1.position.x }) else { return nil }
    let centre = CGPoint(x: rightmost.position.x + rightmost.size.width / 2, y: rightmost.position.y + rightmost.size.height / 2)
    return displays.first { $0.contains(centre) }
  }
}

// MARK: - NotchOverflowController

class NotchOverflowController: NSObject {

  // MARK: - Notch Detection

  private static func currentBoundary() -> NotchBoundary {
    guard let screen = NSScreen.main else {
      return NotchBoundary(hasNotch: false, overflowThresholdX: NotchGeometry.fallbackThresholdX)
    }
    let safeAreaTop: CGFloat
    let auxRightMinX: CGFloat?
    if #available(macOS 12.0, *) {
      safeAreaTop = screen.safeAreaInsets.top
      auxRightMinX = screen.auxiliaryTopRightArea?.minX
    } else {
      safeAreaTop = 0
      auxRightMinX = nil
    }
    return NotchGeometry.computeBoundary(
      screenFrame: screen.frame,
      safeAreaInsetsTop: safeAreaTop,
      auxiliaryTopRightAreaMinX: auxRightMinX
    )
  }

  static var hasNotch: Bool {
    currentBoundary().hasNotch
  }

  /// Show overflow menu anchored to a status item (called from StatusBarController)
  func showOverflowMenuFromSeparator(near item: NSStatusItem) {
    let menu = buildOverflowMenu()
    item.menu = menu
    item.button?.performClick(nil)
    DispatchQueue.main.async {
      item.menu = nil
    }
  }

  // MARK: - Menu Building

  /// Lists the extras behind the notch. An extra that is drawn can be clicked
  /// where it is, and one Hidden Bar parked itself was not lost to the notch,
  /// so neither is listed. Injected `extras` make the build hermetic: nothing
  /// else is read live.
  func buildOverflowMenu(
    extras: [MenuBarExtraInfo]? = nil,
    boundary: CGFloat? = nil,
    windows: [StatusWindow]? = nil,
    displays: [CGRect]? = nil
  ) -> NSMenu {
    let isLive = extras == nil
    let allExtras = extras ?? getAllMenuBarExtras()
    let notch = Self.currentBoundary()
    let hiddenExtras = MenuBarExtraClassifier.classify(
      allExtras,
      boundary: boundary ?? (notch.hasNotch ? notch.overflowThresholdX : nil),
      windows: windows ?? (isLive ? Self.statusWindows() : []),
      displays: displays ?? (isLive ? Self.displayFrames() : [])
    ).hidden

    let menu = NSMenu()
    menu.autoenablesItems = false

    // Title
    menu.addItem(makeSectionHeader(title: "Notch Overflow".localized, fontSize: 12))
    menu.addItem(NSMenuItem.separator())

    // Empty state: nothing could be read at all
    guard !allExtras.isEmpty else {
      let emptyItem = NSMenuItem(
        title: "No items found (grant Accessibility permission)".localized,
        action: nil, keyEquivalent: "")
      emptyItem.isEnabled = false
      menu.addItem(emptyItem)
      return menu
    }

    // The count stays when it is zero, so the user sees nothing is hidden.
    menu.addItem(makeSectionHeader(title: String(format: "Hidden Behind Notch (%d)".localized, hiddenExtras.count)))
    if !hiddenExtras.isEmpty {
      menu.addItem(NSMenuItem.separator())
      for info in hiddenExtras {
        menu.addItem(makeMenuItem(for: info))
      }
    }

    return menu
  }

  // Disabled, non-interactive label. Bold + labelColor (full contrast) rather
  // than secondaryLabelColor/AppKit's default disabled-item dimming, which
  // read poorly against a dark selection highlight.
  private func makeSectionHeader(title: String, fontSize: CGFloat = 13) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    item.isEnabled = false
    item.attributedTitle = NSAttributedString(
      string: title,
      attributes: [
        .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
        .foregroundColor: NSColor.labelColor
      ])
    return item
  }

  // A plain row. Every row is behind the notch, which the header says in
  // words; a warning mark on a row the user is meant to click read as an error.
  private func makeMenuItem(for info: MenuBarExtraInfo) -> NSMenuItem {
    let item = NSMenuItem()
    item.title = (info.title?.isEmpty == false) ? info.title! : info.appName

    if let icon = info.appIcon {
      item.image = icon.resizedForMenu()
    }
    item.representedObject = info
    item.target = self
    item.action = #selector(activateItem(_:))
    return item
  }

  @objc private func activateItem(_ sender: NSMenuItem) {
    guard let info = sender.representedObject as? MenuBarExtraInfo else { return }
    AXUIElementPerformAction(info.element, kAXPressAction as CFString)
  }

  // MARK: - Accessibility

  /// False when the Accessibility permission is missing; asks for it then.
  func ensureAccessibility() -> Bool {
    if AXIsProcessTrusted() { return true }
    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
    AXIsProcessTrustedWithOptions(opts)
    return false
  }

  // MARK: - Window Server

  // Bounds and the on-screen flag need no Screen Recording permission, unlike
  // window names. One call, a few milliseconds.
  private static func statusWindows() -> [StatusWindow] {
    guard let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return [] }
    return all.compactMap { window in
      guard window[kCGWindowLayer as String] as? Int == AutoCollapsePopupGuard.statusLayer,
            let bounds = window[kCGWindowBounds as String] as? NSDictionary,
            let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
      return StatusWindow(frame: frame, isOnScreen: window[kCGWindowIsOnscreen as String] as? Bool ?? false)
    }
  }

  /// The item windows in a fixed order, so two snapshots compare equal when
  /// nothing moved. The window server does not promise an order.
  static func statusWindowSnapshot() -> [StatusWindow] {
    statusWindows().sorted {
      ($0.frame.minX, $0.frame.minY, $0.frame.width, $0.frame.height, $0.isOnScreen ? 1 : 0)
        < ($1.frame.minX, $1.frame.minY, $1.frame.width, $1.frame.height, $1.isOnScreen ? 1 : 0)
    }
  }

  // NSScreen frames start at the primary display's bottom-left; Accessibility
  // and the window server start at its top-left.
  private static func displayFrames() -> [CGRect] {
    guard let primaryHeight = NSScreen.screens.first?.frame.maxY else { return [] }
    return NSScreen.screens.map {
      CGRect(x: $0.frame.minX, y: primaryHeight - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height)
    }
  }

  // MARK: - AX Enumeration

  // Long enough for an app that is only busy, short enough that one which
  // never answers does not hold the menu back. Without it each such app costs
  // the default timeout (1.5 s, measured on macOS 26.6).
  private static let messagingTimeout: Float = 0.5

  // Each app is its own Accessibility round-trip, so all are asked at once, as
  // AccessibilityMenuBarInventory does. Asked one after another, the menu
  // waited for the sum of every app's latency with the app frozen meanwhile:
  // 14 s on a session where about ten helper processes never answer. Results
  // keep the running-app order.
  static func collectExtras<Extra>(count: Int, read: (Int) -> [Extra]) -> [Extra] {
    var results = [[Extra]](repeating: [], count: count)
    let lock = NSLock()
    DispatchQueue.concurrentPerform(iterations: count) { index in
      let extras = read(index)
      lock.lock()
      results[index] = extras
      lock.unlock()
    }
    return results.flatMap { $0 }
  }

  private func getAllMenuBarExtras() -> [MenuBarExtraInfo] {
    let myPID = ProcessInfo.processInfo.processIdentifier
    let apps = NSWorkspace.shared.runningApplications.filter {
      $0.processIdentifier != myPID
        && AccessibilityMenuBarInventory.mayOwnStatusItems(bundleURL: $0.bundleURL, bundleIdentifier: $0.bundleIdentifier)
    }

    return Self.collectExtras(count: apps.count) { index in
      let app = apps[index]
      var results: [MenuBarExtraInfo] = []

      let axApp = AXUIElementCreateApplication(app.processIdentifier)
      AXUIElementSetMessagingTimeout(axApp, Self.messagingTimeout)
      var extrasRef: AnyObject?
      let err = AXUIElementCopyAttributeValue(
        axApp, "AXExtrasMenuBar" as CFString, &extrasRef)
      guard err == .success else { return results }

      var childrenRef: AnyObject?
      let childErr = AXUIElementCopyAttributeValue(
        extrasRef as! AXUIElement,
        kAXChildrenAttribute as CFString, &childrenRef)
      guard childErr == .success,
        let children = childrenRef as? [AXUIElement]
      else { return results }

      for child in children {
        var titleRef: AnyObject?
        AXUIElementCopyAttributeValue(child, kAXTitleAttribute as CFString, &titleRef)

        var posRef: AnyObject?
        AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posRef)
        var pos = CGPoint.zero
        if let pv = posRef { AXValueGetValue(pv as! AXValue, .cgPoint, &pos) }

        var sizeRef: AnyObject?
        AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &sizeRef)
        var size = CGSize.zero
        if let sv = sizeRef { AXValueGetValue(sv as! AXValue, .cgSize, &size) }

        results.append(MenuBarExtraInfo(
          element: child,
          appName: app.localizedName ?? "Unknown",
          appIcon: app.icon,
          title: titleRef as? String,
          pid: app.processIdentifier,
          position: pos,
          size: size
        ))
      }
      return results
    }
  }

}

// MARK: - NSImage Extension

private extension NSImage {
  func resizedForMenu() -> NSImage {
    let target = NSSize(width: 18, height: 18)
    return NSImage(size: target, flipped: false) { rect in
      self.draw(in: rect,
                from: NSRect(origin: .zero, size: self.size),
                operation: .sourceOver, fraction: 1.0)
      return true
    }
  }
}
