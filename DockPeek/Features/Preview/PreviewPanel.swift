import AppKit
import QuartzCore
import SwiftUI

/// Borderless floating panel above the Dock that never takes focus from the app in front.
@MainActor
final class PreviewPanel: NSPanel {
    private let hostingView = FirstMouseHostingView(rootView: AnyView(EmptyView()))

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        // Above the Dock (which sits at the Dock window level).
        level = .popUpMenu
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = hostingView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Replaces the content and places the panel next to `icon` on the screen that holds it.
    func show(_ view: some View, near icon: CGRect) {
        hostingView.rootView = AnyView(view)
        hostingView.layoutSubtreeIfNeeded()
        let size = hostingView.fittingSize
        let screen = NSScreen.screens.first { $0.frame.intersects(icon) } ?? NSScreen.main
        guard let screenFrame = screen?.frame else { return }
        let edge = PreviewLayout.edge(of: icon, on: screenFrame)
        let origin = PreviewLayout.origin(for: size, icon: icon, screen: screenFrame, edge: edge)
        let frame = CGRect(origin: origin, size: size)

        guard !isVisible else {
            // Through the animator, so a still running entrance glide is replaced, not finished.
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                animator().setFrame(frame, display: true)
            }
            return
        }
        // Fade in while gliding a few points away from the Dock, like a popover.
        let offset = Self.slideOffset(toward: edge)
        setFrame(frame.offsetBy(dx: offset.x, dy: offset.y), display: false)
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
            animator().setFrame(frame, display: true)
        }
    }

    /// Replaces the content and centers the panel on `screen`, for the window switcher.
    func show(_ view: some View, centeredOn screen: NSScreen) {
        hostingView.rootView = AnyView(view)
        hostingView.layoutSubtreeIfNeeded()
        let size = hostingView.fittingSize
        let visible = screen.visibleFrame
        let frame = CGRect(
            x: (visible.midX - size.width / 2).rounded(),
            y: (visible.midY - size.height / 2).rounded(),
            width: size.width,
            height: size.height
        )
        setFrame(frame, display: true)
        guard !isVisible else { return }
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            animator().alphaValue = 1
        }
    }

    /// Where the panel starts its entrance: a little closer to the Dock.
    private static func slideOffset(toward edge: DockEdge) -> CGPoint {
        let distance: CGFloat = 8
        switch edge {
        case .bottom: return CGPoint(x: 0, y: -distance)
        case .left: return CGPoint(x: -distance, y: 0)
        case .right: return CGPoint(x: distance, y: 0)
        }
    }

    /// Updates the content without moving the panel, e.g. when thumbnails arrive.
    func update(_ view: some View) {
        hostingView.rootView = AnyView(view)
    }

    func hide() {
        orderOut(nil)
    }
}

/// Lets the first click on a thumbnail act right away, although the panel is never key.
private final class FirstMouseHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
