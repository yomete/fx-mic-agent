import AppKit
import ApplicationServices
import CoreGraphics

/// Starts and ends a voice call with Puck in the Amp macOS app. The app's global "Call Puck" shortcut toggles the
/// call, so a squeeze must check for an active call first; an active call shows an "End Call" button.
/// The shortcut calls Puck on the account of Amp's main window, and every window title ends with " — <account>",
/// so a chosen account is called by making one of its windows the main window first.
enum PuckCall {
    static let bundleID = "com.ampcode.amp.macos"
    private static let accountSeparator = " — "

    private static var app: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }

    enum StartResult { case calling, connecting, alreadyInCall, appNotRunning, accountNotOpen }

    /// The shortcut is a toggle and the End Call button appears only once the call is up, so a second squeeze
    /// while the call connects would hang it up. For this long after posting the shortcut, no other is posted.
    private static let connectGrace: TimeInterval = 5
    private static var shortcutPostedAt = Date.distantPast

    /// Posts the Call Puck shortcut when no call is active, on `account` when given (nil: Amp's main window).
    static func start(account: String?) -> StartResult {
        guard app != nil else { return .appNotRunning }
        guard endCallButton() == nil else { return .alreadyInCall }
        guard Date().timeIntervalSince(shortcutPostedAt) > connectGrace else { return .connecting }
        if let account {
            guard let window = windows().first(where: { accountName(of: $0) == account }) else { return .accountNotOpen }
            AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        }
        postShortcut()
        shortcutPostedAt = Date()
        return .calling
    }

    /// Presses End Call. Returns false when no call was active.
    @discardableResult
    static func end() -> Bool {
        guard let button = endCallButton() else { return false }
        shortcutPostedAt = .distantPast     // the call is over: the next squeeze may call again at once
        return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
    }

    /// The accounts that have an open Amp window, in window order.
    static func openAccounts() -> [String] {
        var seen: [String] = []
        for name in windows().compactMap(accountName(of:)) where !seen.contains(name) { seen.append(name) }
        return seen
    }

    private static func postShortcut() {
        let key = CGKeyCode(Settings.shared.puckCallKey)
        var flags: CGEventFlags = []
        for name in Settings.shared.puckCallModifiers {
            switch name {
            case "control": flags.insert(.maskControl)
            case "option": flags.insert(.maskAlternate)
            case "shift": flags.insert(.maskShift)
            case "command": flags.insert(.maskCommand)
            default: break
            }
        }
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }
    }

    private static func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        AXUIElementCopyAttributeValue(e, name as CFString, &value)
        return value
    }

    private static func windows() -> [AXUIElement] {
        guard let app else { return [] }
        return (attr(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement]) ?? []
    }

    private static func accountName(of window: AXUIElement) -> String? {
        guard let title = attr(window, kAXTitleAttribute) as? String,
              let range = title.range(of: accountSeparator, options: .backwards) else { return nil }
        let name = String(title[range.upperBound...])
        return name.isEmpty ? nil : name
    }

    /// The "End Call" button in any Amp window, whichever account the call is on, or nil when no call is active
    /// or Accessibility is not granted.
    private static func endCallButton() -> AXUIElement? {
        var visited = 0
        func find(_ e: AXUIElement, depth: Int) -> AXUIElement? {
            visited += 1
            guard visited < 20000, depth < 60 else { return nil }
            if attr(e, kAXRoleAttribute) as? String == "AXButton",
               attr(e, kAXTitleAttribute) as? String == "End Call" || attr(e, kAXDescriptionAttribute) as? String == "End Call" {
                return e
            }
            for child in (attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
                if let hit = find(child, depth: depth + 1) { return hit }
            }
            return nil
        }
        for window in windows() {
            if let hit = find(window, depth: 0) { return hit }
        }
        return nil
    }
}
