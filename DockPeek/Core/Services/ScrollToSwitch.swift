import AppKit

/// Scrolling on the Dock icon of a running app brings its open windows forward one after the
/// other: down (or toward you) for the next window, up for the previous one.
///
/// The order is taken once when scrolling starts on an icon, because raising a window changes
/// the app's own front-to-back order; it is read again after a short pause or on another icon.
@MainActor
final class ScrollToSwitch {
    /// Scroll distance for one step on a trackpad or Magic Mouse, in points.
    static let preciseStep: CGFloat = 24
    /// A notched mouse wheel switches on every notch.
    static let wheelStep: CGFloat = 1
    /// After this pause the next scroll starts from the app's front window again.
    static let resetAfter: TimeInterval = 1.2

    private let dock: DockObserver
    private let preferences: Preferences
    private var monitor: Any?
    /// The windows being cycled through, and the one in front.
    private var cycle: (app: NSRunningApplication, windows: [AppWindow], index: Int)?
    private var lastScroll: Date?
    private var distance: CGFloat = 0

    init(dock: DockObserver, preferences: Preferences) {
        self.dock = dock
        self.preferences = preferences
    }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let delta = event.scrollingDeltaY
            let isPrecise = event.hasPreciseScrollingDeltas
            let isMomentum = !event.momentumPhase.isEmpty
            MainActor.assumeIsolated {
                self?.handle(delta: delta, isPrecise: isPrecise, isMomentum: isMomentum)
            }
        }
    }

    private func handle(delta: CGFloat, isPrecise: Bool, isMomentum: Bool) {
        // Coasting after the fingers leave the trackpad would race through all windows.
        guard preferences.isScrollToSwitchEnabled, !isMomentum, delta != 0,
              let item = dock.currentItem(),
              item.frame.contains(NSEvent.mouseLocation)
        else { return }

        let now = Date()
        if cycle?.app != item.app || lastScroll.map({ now.timeIntervalSince($0) > Self.resetAfter }) ?? true {
            let windows = WindowService.windows(of: item.app).filter { !$0.isMinimized }
            cycle = (item.app, windows, 0)
            distance = 0
        }
        lastScroll = now

        guard var cycle, cycle.windows.count > 1 else { return }
        distance += delta
        let step = isPrecise ? Self.preciseStep : Self.wheelStep
        guard abs(distance) >= step else { return }
        // Negative deltas scroll the content up, i.e. down the list.
        let direction = distance < 0 ? 1 : -1
        distance = 0
        let count = cycle.windows.count
        cycle.index = (cycle.index + direction + count) % count
        self.cycle = cycle
        WindowService.focus(cycle.windows[cycle.index], of: cycle.app)
    }
}
