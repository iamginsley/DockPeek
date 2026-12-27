import AppKit
import ApplicationServices

/// Lists an app's windows and acts on them through Accessibility.
@MainActor
enum WindowService {
    /// Standard windows of `app` in the current Space, including minimized ones, front to back.
    static func windows(of app: NSRunningApplication) -> [AppWindow] {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        return AX.elements(element, kAXWindowsAttribute).compactMap { window in
            let isMinimized = AX.attribute(window, kAXMinimizedAttribute, as: Bool.self) ?? false
            let subrole = AX.attribute(window, kAXSubroleAttribute, as: String.self)
            // Minimized windows report the subrole AXDialog instead of AXStandardWindow.
            guard AX.attribute(window, kAXRoleAttribute, as: String.self) == kAXWindowRole,
                  subrole == kAXStandardWindowSubrole || isMinimized,
                  let id = AX.windowID(window),
                  let size = AX.size(window), size.width > 40, size.height > 40
            else { return nil }
            let title = AX.attribute(window, kAXTitleAttribute, as: String.self) ?? ""
            let frame = AX.frame(window).flatMap { rect in
                NSScreen.screens.first.map { PreviewLayout.cocoaRect(fromAccessibility: rect, primaryScreenHeight: $0.frame.height) }
            }
            return AppWindow(
                id: id,
                title: title.isEmpty ? (app.localizedName ?? "") : title,
                size: size,
                frame: frame,
                isMinimized: isMinimized,
                element: window
            )
        }
    }

    /// Standard windows of every regular app in the current Space, most recently used first:
    /// open windows in their on-screen stacking order, then hidden and minimized ones.
    static func allWindows() -> [(window: AppWindow, app: NSRunningApplication)] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ownPID
        }
        let stackOrder = onScreenStackOrder()
        let items = apps.flatMap { app in windows(of: app).map { (window: $0, app: app) } }
        // Windows that are not on screen keep a stable order behind the visible ones.
        return items.enumerated()
            .sorted { lhs, rhs in
                let left = stackOrder[lhs.element.window.id].map { ($0, 0) } ?? (Int.max, lhs.offset)
                let right = stackOrder[rhs.element.window.id].map { ($0, 0) } ?? (Int.max, rhs.offset)
                return left < right
            }
            .map(\.element)
    }

    /// Front-to-back position of every window on screen. Needs no Screen Recording access:
    /// only window IDs are read, not titles.
    private static func onScreenStackOrder() -> [CGWindowID: Int] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [:] }
        var order: [CGWindowID: Int] = [:]
        for (index, info) in list.enumerated() {
            guard let id = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { continue }
            order[id] = index
        }
        return order
    }

    /// The app's focused (or main) window, if it is a standard window that is open right now.
    static func openFrontWindow(of app: NSRunningApplication) -> AXUIElement? {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        guard let window = AX.attribute(element, kAXFocusedWindowAttribute, as: AXUIElement.self)
                ?? AX.attribute(element, kAXMainWindowAttribute, as: AXUIElement.self),
              AX.attribute(window, kAXMinimizedAttribute, as: Bool.self) == false,
              AX.attribute(window, kAXSubroleAttribute, as: String.self) == kAXStandardWindowSubrole
        else { return nil }
        return window
    }

    static func minimize(_ window: AXUIElement) {
        AX.set(window, kAXMinimizedAttribute, kCFBooleanTrue)
    }

    /// Brings the window to the front, restoring it from the Dock if it was minimized.
    static func focus(_ window: AppWindow, of app: NSRunningApplication) {
        guard let element = window.element else { return }
        if app.isHidden {
            app.unhide()
        }
        if window.isMinimized {
            AX.set(element, kAXMinimizedAttribute, kCFBooleanFalse)
        }
        AX.set(element, kAXMainAttribute, kCFBooleanTrue)
        AX.perform(element, kAXRaiseAction)
        app.activate()
    }

    static func minimize(_ window: AppWindow) {
        guard let element = window.element else { return }
        minimize(element)
    }

    /// Brings the window forward and switches it into or out of full screen, like the green
    /// title bar button.
    static func toggleFullScreen(_ window: AppWindow, of app: NSRunningApplication) {
        guard let element = window.element else { return }
        focus(window, of: app)
        let isFullScreen = AX.attribute(element, fullScreenAttribute, as: Bool.self) ?? false
        let value: CFBoolean = isFullScreen ? kCFBooleanFalse! : kCFBooleanTrue!
        guard window.isMinimized else {
            AX.set(element, fullScreenAttribute, value)
            return
        }
        // A window coming back from the Dock ignores the switch until its restore animation ends.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            AX.set(element, fullScreenAttribute, value)
        }
    }

    /// Not among the SDK's constants, but every standard window reports it.
    private static let fullScreenAttribute = "AXFullScreen"

    /// Presses the window's close button, so the app can still ask about unsaved changes.
    static func close(_ window: AppWindow) {
        guard let element = window.element,
              let button = AX.attribute(element, kAXCloseButtonAttribute, as: AXUIElement.self)
        else { return }
        AX.perform(button, kAXPressAction)
    }
}
