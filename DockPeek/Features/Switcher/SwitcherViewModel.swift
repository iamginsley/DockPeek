import AppKit
import ApplicationServices

/// Alt+Tab for windows: ⌥Tab opens a switcher with every window of every app, Tab and the
/// arrow keys move the selection, releasing ⌥ brings the selected window forward.
/// A quick ⌥Tab switches to the previous window without showing anything, like in Windows.
@MainActor
final class SwitcherViewModel {
    /// A quick ⌥Tab within this time switches without the switcher flashing up.
    static let showDelay: Duration = .milliseconds(120)
    /// Thumbnail size in the switcher, independent of the Dock preview setting.
    static let box = ThumbnailSize.medium.box
    /// Share of the screen the switcher may cover.
    static let screenShare: CGFloat = 0.85
    /// Height of a card apart from its thumbnail: padding, spacing and the title row.
    static let cardChrome: CGFloat = SwitcherView.cardPadding * 2 + 8 + 18
    /// Height of the caption below the cards, with its spacing.
    static let captionHeight: CGFloat = 32

    private let preferences: Preferences
    private let keys = SwitcherKeyTap()
    private let thumbnailService = ThumbnailService()
    private let panel = PreviewPanel()
    private var content = SwitcherContent.empty
    private var isOpen = false
    private var showTask: Task<Void, Never>?
    private var accessTimer: Timer?
    private var clickMonitor: Any?
    /// Pointer position when the switcher opened; hovering selects only once it moved.
    private var openedAt: CGPoint?

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    /// Installs the ⌥Tab listener once Accessibility is granted.
    func start() {
        keys.isEnabled = { [weak self] in self?.preferences.isSwitcherEnabled ?? false }
        keys.onCommand = { [weak self] command in self?.handle(command) ?? false }
        // Listing every app's windows must not hang on one app that does not answer.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1)
        guard !keys.start() else { return }
        // The grant takes effect without a restart; pick it up as soon as it arrives.
        accessTimer?.invalidate()
        accessTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, PermissionService.hasAccessibility, self.keys.start() else { return }
                self.accessTimer?.invalidate()
                self.accessTimer = nil
            }
        }
    }

    // MARK: - Commands

    private func handle(_ command: SwitcherCommand) -> Bool {
        switch command {
        case .open(let backward):
            return open(backward: backward)
        case .move(let step):
            select(content.selection + step)
        case .moveRow(let step):
            select(content.selection + step * content.columns)
        case .commit:
            commit()
        case .cancel:
            close()
        }
        return true
    }

    private func open(backward: Bool) -> Bool {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let screen else { return false }
        var items = WindowService.allWindows().map { SwitcherItem(window: $0.window, app: $0.app) }
        // No windows at all: let ⌥Tab reach the app in front.
        guard !items.isEmpty else { return false }

        let box = Self.box
        let visible = screen.visibleFrame
        let columns = SwitcherView.columns(for: items.count, in: box, maxWidth: visible.width * Self.screenShare)
        let rowHeight = box.height + Self.cardChrome + SwitcherView.spacing
        let available = visible.height * Self.screenShare - SwitcherView.padding * 2 - Self.captionHeight
        let maxRows = max(1, Int((available + SwitcherView.spacing) / rowHeight))
        items = Array(items.prefix(columns * maxRows))

        // The window in front is already where the user is; start on the one before it.
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let frontIsFirst = items.first?.app.processIdentifier == frontPID && items.first?.window.isMinimized == false
        let start: Int
        if items.count == 1 {
            start = 0
        } else if backward {
            start = items.count - 1
        } else {
            start = frontIsFirst ? 1 : 0
        }

        content = SwitcherContent(
            items: items,
            thumbnails: Dictionary(uniqueKeysWithValues: items.compactMap { item in
                thumbnailService.cached(item.id).map { (item.id, $0) }
            }),
            selection: start,
            columns: columns,
            box: box,
            style: preferences.previewStyle
        )
        isOpen = true
        keys.isActive = true
        openedAt = NSEvent.mouseLocation

        showTask?.cancel()
        showTask = Task { [weak self] in
            try? await Task.sleep(for: Self.showDelay)
            guard !Task.isCancelled, let self, self.isOpen else { return }
            self.panel.show(self.view, centeredOn: screen)
            self.installClickMonitor()
            self.loadThumbnails()
        }
        return true
    }

    private func select(_ index: Int) {
        guard isOpen, !content.items.isEmpty else { return }
        let count = content.items.count
        // Wraps around at both ends.
        content.selection = ((index % count) + count) % count
        if panel.isVisible { panel.update(view) }
    }

    private func commit() {
        guard isOpen else { return }
        let item = content.selectedItem
        close()
        if let item {
            WindowService.focus(item.window, of: item.app)
        }
    }

    private func close() {
        isOpen = false
        keys.isActive = false
        showTask?.cancel()
        showTask = nil
        openedAt = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        panel.hide()
    }

    // MARK: - Panel

    private var view: SwitcherView {
        SwitcherView(
            content: content,
            onHover: { [weak self] index in
                guard let self, let openedAt = self.openedAt, NSEvent.mouseLocation != openedAt else { return }
                self.select(index)
            },
            onCommit: { [weak self] index in
                guard let self else { return }
                self.select(index)
                self.commit()
            }
        )
    }

    private func loadThumbnails() {
        let windows = content.items.map(\.window)
        Task { [weak self] in
            guard let self else { return }
            let images = await self.thumbnailService.capture(windows, in: Self.box)
            guard self.isOpen, self.panel.isVisible, !images.isEmpty else { return }
            self.content.thumbnails.merge(images) { $1 }
            self.panel.update(self.view)
        }
    }

    /// A click outside the switcher closes it without switching.
    private func installClickMonitor() {
        guard clickMonitor == nil else { return }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }
}
