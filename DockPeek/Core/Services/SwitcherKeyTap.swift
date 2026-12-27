import AppKit
import CoreGraphics

/// What the keyboard asks of the window switcher.
enum SwitcherCommand: Equatable {
    /// ⌥Tab (⌥⇧Tab backwards) while the switcher is closed.
    case open(backward: Bool)
    /// Move the selection by a number of cards (Tab, ⇧Tab, ←, →).
    case move(Int)
    /// Move the selection one row up or down (↑, ↓).
    case moveRow(Int)
    /// ⌥ released, Return or Space: switch to the selected window.
    case commit
    /// Escape: close without switching.
    case cancel
}

/// Listens for ⌥Tab system-wide with a Quartz event tap, so the app in front never sees it
/// while DockPeek handles it. Needs the Accessibility permission.
///
/// While the switcher is open every key press goes to it (and is kept from the app in front),
/// and releasing ⌥ commits the selection, like Alt+Tab in Windows.
@MainActor
final class SwitcherKeyTap {
    /// Whether ⌥Tab should open the switcher at all (checked on every press).
    var isEnabled: () -> Bool = { true }
    /// Returns whether the command was handled; an unhandled ⌥Tab reaches the app in front.
    var onCommand: (SwitcherCommand) -> Bool = { _ in false }
    /// Set by the switcher while it is open.
    var isActive = false

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    private enum Key {
        static let tab: Int64 = 48
        static let returnKey: Int64 = 36
        static let space: Int64 = 49
        static let escape: Int64 = 53
        static let left: Int64 = 123
        static let right: Int64 = 124
        static let down: Int64 = 125
        static let up: Int64 = 126
    }

    var isRunning: Bool { tap != nil }

    /// Installs the tap. Fails without the Accessibility permission; call again once granted.
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: switcherTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            log.error("Switcher: event tap not created")
            return false
        }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    /// Decides what to do with one event; returns true to keep it from the app in front.
    fileprivate func handle(type: CGEventType, keyCode: Int64, flags: CGEventFlags) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // macOS turns a slow tap off; turn it back on.
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false

        case .flagsChanged:
            if isActive, !flags.contains(.maskAlternate) {
                _ = onCommand(.commit)
            }
            return false

        case .keyDown:
            let isOptionTab = keyCode == Key.tab
                && flags.contains(.maskAlternate)
                && flags.isDisjoint(with: [.maskCommand, .maskControl])
            let backward = flags.contains(.maskShift)
            guard isActive else {
                guard isOptionTab, isEnabled() else { return false }
                return onCommand(.open(backward: backward))
            }
            switch keyCode {
            case Key.tab: _ = onCommand(.move(backward ? -1 : 1))
            case Key.left: _ = onCommand(.move(-1))
            case Key.right: _ = onCommand(.move(1))
            case Key.up: _ = onCommand(.moveRow(-1))
            case Key.down: _ = onCommand(.moveRow(1))
            case Key.returnKey, Key.space: _ = onCommand(.commit)
            case Key.escape: _ = onCommand(.cancel)
            default: break
            }
            // Nothing typed while the switcher is open reaches the app in front.
            return true

        default:
            return false
        }
    }
}

/// C callback of the event tap. Runs on the main run loop (see `start`).
private func switcherTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let keyTap = Unmanaged<SwitcherKeyTap>.fromOpaque(refcon).takeUnretainedValue()
    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
    let flags = event.flags
    let swallow = MainActor.assumeIsolated {
        keyTap.handle(type: type, keyCode: keyCode, flags: flags)
    }
    return swallow ? nil : Unmanaged.passUnretained(event)
}
