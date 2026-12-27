import SwiftUI

/// What the preview panel shows: one app's windows, arranged in rows.
struct PreviewContent {
    var appName: String
    var appIcon: NSImage?
    var rows: [[AppWindow]]
    var thumbnails: [CGWindowID: NSImage]
    /// Largest thumbnail, in points.
    var box: CGSize
    /// The app's front window while the app is active; it gets a quiet accent ring.
    var activeWindowID: CGWindowID?
    var style: PreviewStyle = .glass
    /// Color of the hover ring and glow.
    var accent: Color = .accentColor
    var elements = PreviewElements()

    @MainActor static let empty = PreviewContent(appName: "", appIcon: nil, rows: [], thumbnails: [:], box: ThumbnailSize.medium.box)

    var windowCount: Int { rows.reduce(0) { $0 + $1.count } }
}

/// What the preview's buttons and the pointer ask for.
struct PreviewActions {
    var focus: (AppWindow) -> Void = { _ in }
    var close: (AppWindow) -> Void = { _ in }
    var minimize: (AppWindow) -> Void = { _ in }
    var toggleFullScreen: (AppWindow) -> Void = { _ in }
    var closeAll: () -> Void = {}
    var minimizeAll: () -> Void = {}
    /// Reports the window under the pointer, so a middle-click can close it.
    var hover: (CGWindowID, Bool) -> Void = { _, _ in }
}

/// Window thumbnails above a Dock icon, like the taskbar previews in Windows: a glass panel
/// with the app's name on top and one card per window. Each card has a small title bar: the
/// window title, and on hover the traffic lights, so a window can be closed, minimized or made
/// full screen without leaving the app in front.
struct PreviewView: View {
    let content: PreviewContent
    let actions: PreviewActions

    /// Inset of the glass panel around header and cards.
    static let padding: CGFloat = 10
    /// Space between cards.
    static let spacing: CGFloat = 10
    static let cardPadding: CGFloat = 8
    static let minimumCardWidth: CGFloat = 170
    static let panelCornerRadius: CGFloat = 22
    static let cardCornerRadius: CGFloat = 14

    static func thumbnailSize(for window: AppWindow, in box: CGSize) -> CGSize {
        PreviewLayout.thumbnailSize(for: window.size, in: box)
    }

    static func cardWidth(for window: AppWindow, in box: CGSize) -> CGFloat {
        // Small thumbnails still leave room for the traffic lights and a readable title.
        max(thumbnailSize(for: window, in: box).width, min(minimumCardWidth, box.width)) + cardPadding * 2
    }

    /// Splits windows into rows that fit `maxWidth`, so many windows wrap instead of
    /// running off the screen.
    static func rows(for windows: [AppWindow], in box: CGSize, maxWidth: CGFloat) -> [[AppWindow]] {
        var rows: [[AppWindow]] = []
        var row: [AppWindow] = []
        var width = padding * 2
        for window in windows {
            let cardWidth = cardWidth(for: window, in: box)
            if !row.isEmpty, width + spacing + cardWidth > maxWidth {
                rows.append(row)
                row = []
                width = padding * 2
            }
            width += (row.isEmpty ? 0 : spacing) + cardWidth
            row.append(window)
        }
        if !row.isEmpty { rows.append(row) }
        return rows
    }

    @State private var isPanelHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            if content.elements.showsHeader {
                PreviewHeader(
                    appName: content.appName,
                    appIcon: content.appIcon,
                    windowCount: content.windowCount,
                    showsWindowCount: content.elements.showsWindowCount,
                    showsActions: isPanelHovered,
                    onMinimizeAll: actions.minimizeAll,
                    onCloseAll: actions.closeAll
                )
            }
            ForEach(content.rows.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: Self.spacing) {
                    ForEach(content.rows[index]) { window in
                        WindowCard(
                            window: window,
                            box: content.box,
                            thumbnail: content.thumbnails[window.id],
                            appIcon: content.appIcon,
                            isActive: window.id == content.activeWindowID,
                            accent: content.accent,
                            elements: content.elements,
                            onFocus: { actions.focus(window) },
                            onClose: { actions.close(window) },
                            onMinimize: { actions.minimize(window) },
                            onFullScreen: { actions.toggleFullScreen(window) },
                            onHover: { actions.hover(window.id, $0) }
                        )
                    }
                }
            }
        }
        .padding(Self.padding)
        .modifier(PanelMaterial(style: content.style, cornerRadius: Self.panelCornerRadius))
        .onHover { isPanelHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isPanelHovered)
        .fixedSize()
    }
}

// MARK: - Material

/// The panel's background in the style chosen in the settings.
private struct PanelMaterial: ViewModifier {
    let style: PreviewStyle
    let cornerRadius: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        switch style {
        case .glass:
            content.glassEffect(.regular, in: shape)
        case .clear:
            content.glassEffect(.clear, in: shape)
        case .frosted:
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.12)))
        }
    }
}

// MARK: - Header

/// App icon and name, the window count, and on hover „Alle minimieren“ / „Alle schließen“.
private struct PreviewHeader: View {
    let appName: String
    let appIcon: NSImage?
    let windowCount: Int
    let showsWindowCount: Bool
    let showsActions: Bool
    let onMinimizeAll: () -> Void
    let onCloseAll: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let appIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .frame(width: 20, height: 20)
                    .accessibilityHidden(true)
            }
            Text(appName)
                .font(.headline)
                .lineLimit(1)
            if showsWindowCount, windowCount > 1 {
                Text("\(windowCount)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(.fill.secondary))
                    .accessibilityLabel("\(windowCount) Fenster")
            }
            Spacer(minLength: 12)
            if windowCount > 1 {
                HStack(spacing: 2) {
                    HeaderButton(symbol: "minus", label: "Alle minimieren", action: onMinimizeAll)
                    HeaderButton(symbol: "xmark", label: "Alle schließen", isDestructive: true, action: onCloseAll)
                }
                .opacity(showsActions ? 1 : 0)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 2)
    }
}

private struct HeaderButton: View {
    let symbol: String
    let label: LocalizedStringKey
    var isDestructive = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption.weight(.bold))
                .foregroundStyle(foreground)
                .frame(width: 24, height: 24)
                .background(Circle().fill(background))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(Text(label))
        .accessibilityLabel(Text(label))
    }

    private var foreground: AnyShapeStyle {
        guard isHovered else { return AnyShapeStyle(.secondary) }
        return isDestructive ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary)
    }

    private var background: AnyShapeStyle {
        guard isHovered else { return AnyShapeStyle(Color.clear) }
        return isDestructive ? AnyShapeStyle(Color.red) : AnyShapeStyle(.fill.secondary)
    }
}

// MARK: - Card

private struct WindowCard: View {
    let window: AppWindow
    let box: CGSize
    let thumbnail: NSImage?
    let appIcon: NSImage?
    let isActive: Bool
    let accent: Color
    let elements: PreviewElements
    let onFocus: () -> Void
    let onClose: () -> Void
    let onMinimize: () -> Void
    let onFullScreen: () -> Void
    let onHover: (Bool) -> Void

    @State private var isHovered = false

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: PreviewView.cardCornerRadius, style: .continuous)
    }

    var body: some View {
        let size = PreviewView.thumbnailSize(for: window, in: box)
        VStack(alignment: .leading, spacing: 8) {
            if elements.showsTitles || elements.showsTrafficLights {
                titleBar
            }
            thumbnailView
                .frame(width: size.width, height: size.height)
                .frame(maxWidth: .infinity)
        }
        .padding(PreviewView.cardPadding)
        .frame(width: PreviewView.cardWidth(for: window, in: box))
        .background(shape.fill(Color.primary.opacity(isHovered ? 0.1 : 0.05)))
        .overlay(shape.strokeBorder(borderStyle, lineWidth: isHovered ? 2 : 1))
        .shadow(color: isHovered ? accent.opacity(0.45) : .clear, radius: 10)
        .scaleEffect(isHovered ? 1.02 : 1)
        .contentShape(shape)
        .onHover { hovering in
            isHovered = hovering
            onHover(hovering)
        }
        .animation(.spring(duration: 0.2, bounce: 0.25), value: isHovered)
        .onTapGesture(perform: onFocus)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(window.isMinimized ? "\(window.title), minimiert" : window.title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onFocus)
        .accessibilityAction(named: "Fenster schließen", onClose)
        .accessibilityAction(named: "Fenster minimieren", onMinimize)
        .accessibilityAction(named: "Vollbild", onFullScreen)
    }

    /// Like a window's title bar: the title across the card, and on hover the traffic lights
    /// slide in on the left.
    private var titleBar: some View {
        HStack(spacing: 8) {
            if isHovered, elements.showsTrafficLights {
                TrafficLights(
                    canMinimize: !window.isMinimized,
                    onClose: onClose,
                    onMinimize: onMinimize,
                    onFullScreen: onFullScreen
                )
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
            if elements.showsTitles {
                Text(window.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(isHovered ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(window.title)
            }
            Spacer(minLength: 0)
        }
        // Same height with and without the buttons, so the thumbnail does not jump.
        .frame(height: TrafficLight.diameter + 8)
        .padding(.horizontal, 2)
    }

    /// Accent ring on hover, a quieter one for the app's front window, a hairline otherwise.
    private var borderStyle: AnyShapeStyle {
        if isHovered { return AnyShapeStyle(accent) }
        if isActive { return AnyShapeStyle(accent.opacity(0.55)) }
        return AnyShapeStyle(Color.primary.opacity(0.1))
    }

    @ViewBuilder
    private var thumbnailView: some View {
        let thumbnailShape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        if let thumbnail {
            Image(nsImage: thumbnail)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .clipShape(thumbnailShape)
                .overlay(thumbnailShape.strokeBorder(Color.primary.opacity(0.08)))
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                .opacity(window.isMinimized ? 0.6 : 1)
                .overlay(alignment: .bottomTrailing) {
                    if window.isMinimized { minimizedBadge.padding(6) }
                }
        } else {
            thumbnailShape
                .fill(.fill.tertiary)
                .overlay {
                    VStack(spacing: 6) {
                        if let appIcon {
                            Image(nsImage: appIcon)
                                .resizable()
                                .frame(width: 48, height: 48)
                        }
                        if window.isMinimized { minimizedBadge }
                    }
                }
        }
    }

    private var minimizedBadge: some View {
        Text("Minimiert")
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.regularMaterial, in: Capsule())
    }
}

// MARK: - Traffic lights

/// Close, minimize and full screen, in the colors of the macOS window buttons; the symbols
/// appear when the pointer is over the buttons, as in a real title bar.
private struct TrafficLights: View {
    let canMinimize: Bool
    let onClose: () -> Void
    let onMinimize: () -> Void
    let onFullScreen: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 6) {
            TrafficLight(color: .red, symbol: "xmark", label: "Fenster schließen",
                         showsSymbol: isHovered, action: onClose)
            TrafficLight(color: .yellow, symbol: "minus", label: "Fenster minimieren",
                         showsSymbol: isHovered, action: onMinimize)
                .disabled(!canMinimize)
                .opacity(canMinimize ? 1 : 0.35)
            TrafficLight(color: .green, symbol: "arrow.up.left.and.arrow.down.right", label: "Vollbild",
                         showsSymbol: isHovered, action: onFullScreen)
        }
        .onHover { isHovered = $0 }
    }
}

private struct TrafficLight: View {
    let color: Color
    let symbol: String
    let label: LocalizedStringKey
    let showsSymbol: Bool
    let action: () -> Void

    static let diameter: CGFloat = 12

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(color)
                .overlay(Circle().strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
                .overlay {
                    Image(systemName: symbol)
                        .font(.system(size: 7, weight: .heavy))
                        .foregroundStyle(.black.opacity(0.55))
                        .opacity(showsSymbol ? 1 : 0)
                }
                .frame(width: Self.diameter, height: Self.diameter)
                // A slightly larger hit area than the dot itself.
                .padding(2)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(Text(label))
        .accessibilityLabel(Text(label))
    }
}
