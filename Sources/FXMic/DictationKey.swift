import CoreGraphics
import Foundation

/// Holds the push-to-talk key of a dictation app (Wispr Flow and the like) while the handle is squeezed,
/// so that app records, transcribes and types into whatever is frontmost. FXMic transcribes nothing in this mode.
enum DictationKey {
    private(set) static var isDown = false

    /// Modifier keys travel as flagsChanged events and need their flag set; any other key is a plain key event.
    private static func flags(for key: CGKeyCode) -> CGEventFlags {
        switch key {
        case 54, 55: return .maskCommand
        case 56, 60: return .maskShift
        case 58, 61: return .maskAlternate
        case 59, 62: return .maskControl
        case 63: return .maskSecondaryFn
        default: return []
        }
    }

    private static func post(_ key: CGKeyCode, down: Bool) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { return }
        event.flags = down ? flags(for: key) : []
        event.post(tap: .cghidEventTap)
    }

    static func hold() {
        guard !isDown else { return }
        isDown = true
        post(CGKeyCode(Settings.shared.dictationKey), down: true)
    }

    static func release() {
        guard isDown else { return }
        isDown = false
        post(CGKeyCode(Settings.shared.dictationKey), down: false)
    }

    /// Taps the dictation app's dismiss key while its key is still held, then lets go: nothing is typed.
    static func cancel() {
        guard isDown else { return }
        let dismiss = CGKeyCode(Settings.shared.dictationCancelKey)
        post(dismiss, down: true)
        post(dismiss, down: false)
        release()
    }
}
