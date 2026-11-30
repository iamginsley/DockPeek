import AppKit
import ApplicationServices
import OSLog

let log = Logger(subsystem: "com.iamginsley.dockpeek", category: "dock")

/// Watches the Dock through Accessibility and reports which app icon the pointer is over.
///
/// The Dock marks the icon under the pointer as the selected child of its icon list and posts
/// `kAXSelectedChildrenChangedNotification` whenever that changes, so no mouse polling is needed.
@MainActor
final class DockObserver {
    /// Called with the hovered running app, or nil when the pointer leaves the app icons.
    var onHover: ((DockItem?) -> Void)?

    private var observer: AXObserver?
    private var list: AXUIElement?
    private var appsObservation: NSKeyValueObservation?
    private var watchdog: Timer?
    /// The Dock process the observer is attached to.
    private var dockPID: pid_t?
    private var reattachTask: Task<Void, Never>?

    private nonisolated static let dockBundleID = "com.apple.dock"

    /// Retries come quickly at first (a fresh Dock needs a moment), then slower, but never stop.
    static let fastAttempts = 20
    static let fastRetryInterval: Duration = .milliseconds(500)
    static let slowRetryInterval: Duration = .seconds(5)
    /// How often the watchdog checks that the observer is still attached to a live Dock.
    static let watchdogInterval: TimeInterval = 5

    func start() {
        reattach()
        // The Dock restarts after some settings changes (and when it crashes). Its old
        // Accessibility elements die with it, so attach to the new process. NSWorkspace posts
        // no launch or terminate notifications for the Dock; the running-app list changes,
        // and a watchdog catches anything else.
        appsObservation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.checkDockProcess() }
        }
        watchdog = Timer.scheduledTimer(withTimeInterval: Self.watchdogInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkDockProcess() }
        }
    }

    func stop() {
        reattachTask?.cancel()
        reattachTask = nil
        detach()
        appsObservation?.invalidate()
        appsObservation = nil
        watchdog?.invalidate()
        watchdog = nil
    }

    /// Attaches to the Dock, retrying until it works.
    func reattach() {
        reattachTask?.cancel()
        reattachTask = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                attempt += 1
                guard let self else { return }
                if self.attach() {
                    if attempt > 1 { log.info("Attached to Dock after \(attempt) attempts") }
                    self.reattachTask = nil
                    return
                }
                try? await Task.sleep(for: attempt < Self.fastAttempts ? Self.fastRetryInterval : Self.slowRetryInterval)
            }
        }
    }

    /// Reattaches when the Dock process the observer belongs to is gone, or the Dock has
    /// rebuilt its icon list (which it can do without restarting, e.g. on display changes).
    ///
    /// Checks the process itself: the running-app list sometimes briefly lacks the Dock while
    /// it updates, which must not count as a restart.
    private func checkDockProcess() {
        if let dockPID, kill(dockPID, 0) == 0, let list,
           AX.attribute(list, kAXRoleAttribute, as: String.self) == kAXListRole {
            return
        }
        guard reattachTask == nil else { return } // already attaching
        if let dockPID {
            log.info("Lost the Dock (process \(dockPID)), attaching again")
            detach()
            onHover?(nil)
        }
        reattach()
    }

    private static func dockProcess() -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: dockBundleID).first { !$0.isTerminated }
    }

    /// The app icon currently under the pointer, read straight from the Dock.
    func currentItem() -> DockItem? {
        guard let list else { return nil }
        return AX.elements(list, kAXSelectedChildrenAttribute).first.flatMap(Self.item(for:))
    }

    /// Returns whether the observer is in place.
    @discardableResult
    private func attach() -> Bool {
        detach()
        guard let dock = Self.dockProcess() else {
            log.error("Dock process not found")
            return false
        }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        guard let list = AX.elements(app, kAXChildrenAttribute).first(where: {
            AX.attribute($0, kAXRoleAttribute, as: String.self) == kAXListRole
        }) else {
            log.error("Dock icon list not found, trusted: \(AXIsProcessTrusted())")
            return false
        }

        var observer: AXObserver?
        let callback: AXObserverCallback = { _, _, _, refcon in
            guard let refcon else { return }
            let dockObserver = Unmanaged<DockObserver>.fromOpaque(refcon).takeUnretainedValue()
            // The observer's run loop source is on the main run loop.
            MainActor.assumeIsolated { dockObserver.selectionChanged() }
        }
        let created = AXObserverCreate(dock.processIdentifier, callback, &observer)
        guard created == .success, let observer else {
            log.error("AXObserverCreate failed: \(created.rawValue)")
            return false
        }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let added = AXObserverAddNotification(observer, list, kAXSelectedChildrenChangedNotification as CFString, refcon)
        log.info("Attached to Dock list, add notification: \(added.rawValue)")
        guard added == .success else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        self.observer = observer
        self.list = list
        dockPID = dock.processIdentifier
        return true
    }

    private func detach() {
        if let observer, let list {
            AXObserverRemoveNotification(observer, list, kAXSelectedChildrenChangedNotification as CFString)
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observer = nil
        list = nil
        dockPID = nil
    }

    private func selectionChanged() {
        let item = currentItem()
        if let list, item == nil, let element = AX.elements(list, kAXSelectedChildrenAttribute).first {
            let subrole = AX.attribute(element, kAXSubroleAttribute, as: String.self) ?? "-"
            let running = AX.attribute(element, "AXIsApplicationRunning", as: Bool.self).map(String.init) ?? "-"
            let url = AX.attribute(element, kAXURLAttribute, as: URL.self)?.path ?? "-"
            log.debug("Hover on non-app item: subrole \(subrole), running \(running), url \(url)")
        } else {
            log.debug("Hover: \(item?.app.localizedName ?? "none")")
        }
        onHover?(item)
    }

    /// A Dock icon of a running app, with its frame. Folders, Trash and apps that are not
    /// running return nil.
    private static func item(for element: AXUIElement) -> DockItem? {
        guard AX.attribute(element, kAXSubroleAttribute, as: String.self) == "AXApplicationDockItem",
              AX.attribute(element, "AXIsApplicationRunning", as: Bool.self) == true,
              let url = AX.attribute(element, kAXURLAttribute, as: URL.self),
              let axFrame = AX.frame(element),
              let primary = NSScreen.screens.first
        else { return nil }
        let path = url.standardizedFileURL.path
        guard let app = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleURL?.standardizedFileURL.path == path
        }) else { return nil }
        let frame = PreviewLayout.cocoaRect(fromAccessibility: axFrame, primaryScreenHeight: primary.frame.height)
        return DockItem(app: app, frame: frame)
    }
}
