import SwiftUI

/// One window in the switcher, with the app it belongs to.
struct SwitcherItem: Identifiable {
    let window: AppWindow
    let app: NSRunningApplication

    var id: CGWindowID { window.id }
}

/// What the switcher shows.
struct SwitcherContent {
    var items: [SwitcherItem]
    var thumbnails: [CGWindowID: NSImage]
    var selection: Int
    var columns: Int
    /// Largest thumbnail, in points.
    var box: CGSize
    var style: PreviewStyle

    @MainActor static let empty = SwitcherContent(
        items: [], thumbnails: [:], selection: 0, columns: 1, box: ThumbnailSize.medium.box, style: .glass
    )

    var rows: [[Int]] {
        stride(from: 0, to: items.count, by: max(columns, 1)).map { start in
            Array(start..<min(start + max(columns, 1), items.count))
        }
    }

    var selectedItem: SwitcherItem? {
        items.indices.contains(selection) ? items[selection] : nil
    }
}

/// Alt+Tab for windows: every window of every app as a card, the selected one with an accent
/// ring, and the selected window's title and app below, like the Windows task switcher.
struct SwitcherView: View {
    let content: SwitcherContent
    /// The pointer is over a card.
    let onHover: (Int) -> Void
    /// A card was clicked.
    let onCommit: (Int) -> Void

    static let padding: CGFloat = 14
    static let spacing: CGFloat = 12
    static let cardPadding: CGFloat = 8
    static let cornerRadius: CGFloat = 26

    /// Width of one card, the same for all so the grid lines up.
    static func cardWidth(in box: CGSize) -> CGFloat {
        box.width + cardPadding * 2
    }

    /// How many cards fit next to each other in `maxWidth`.
    static func columns(for count: Int, in box: CGSize, maxWidth: CGFloat) -> Int {
        let card = cardWidth(in: box)
        let fitting = Int((maxWidth - padding * 2 + spacing) / (card + spacing))
        return max(1, min(count, fitting))
    }

    var body: some View {
        VStack(spacing: Self.spacing) {
            VStack(alignment: .leading, spacing: Self.spacing) {
                ForEach(content.rows, id: \.first) { row in
                    HStack(alignment: .top, spacing: Self.spacing) {
                        ForEach(row, id: \.self) { index in
                            SwitcherCard(
                                item: content.items[index],
                                box: content.box,
                                thumbnail: content.thumbnails[content.items[index].id],
                                isSelected: index == content.selection
                            )
                            .onHover { if $0 { onHover(index) } }
                            .onTapGesture { onCommit(index) }
                        }
                    }
                }
            }
            if let selected = content.selectedItem {
                caption(for: selected)
            }
        }
        .padding(Self.padding)
        .modifier(PanelMaterial(style: content.style, cornerRadius: Self.cornerRadius))
        .animation(.easeOut(duration: 0.12), value: content.selection)
        .fixedSize()
    }

    /// The full title of the selected window, which the cards may have to cut.
    private func caption(for item: SwitcherItem) -> some View {
        HStack(spacing: 6) {
            Text(item.window.title)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.middle)
            if let name = item.app.localizedName, name != item.window.title {
                Text("– \(name)")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: 520)
        .accessibilityHidden(true)
    }
}

private struct SwitcherCard: View {
    let item: SwitcherItem
    let box: CGSize
    let thumbnail: NSImage?
    let isSelected: Bool

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            thumbnailView
                .frame(width: box.width, height: box.height)
            HStack(spacing: 6) {
                if let icon = item.app.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 18, height: 18)
                        .accessibilityHidden(true)
                }
                Text(item.window.title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(width: box.width, alignment: .leading)
        }
        .padding(SwitcherView.cardPadding)
        .background(shape.fill(Color.primary.opacity(isSelected ? 0.12 : 0.04)))
        .overlay(shape.strokeBorder(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(0.08)),
                                    lineWidth: isSelected ? 2.5 : 1))
        .shadow(color: isSelected ? Color.accentColor.opacity(0.45) : .clear, radius: 12)
        .scaleEffect(isSelected ? 1.03 : 1)
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var accessibilityText: String {
        let app = item.app.localizedName ?? ""
        return item.window.isMinimized ? "\(item.window.title), \(app), minimiert" : "\(item.window.title), \(app)"
    }

    @ViewBuilder
    private var thumbnailView: some View {
        let thumbnailShape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let size = PreviewLayout.thumbnailSize(for: item.window.size, in: box)
        ZStack {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size.width, height: size.height)
                    .clipShape(thumbnailShape)
                    .overlay(thumbnailShape.strokeBorder(Color.primary.opacity(0.08)))
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                    .opacity(item.window.isMinimized ? 0.6 : 1)
            } else {
                thumbnailShape
                    .fill(.fill.tertiary)
                    .overlay {
                        if let icon = item.app.icon {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 56, height: 56)
                        }
                    }
            }
        }
        .frame(width: box.width, height: box.height)
        .overlay(alignment: .bottomTrailing) {
            if item.window.isMinimized {
                Text("Minimiert")
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.regularMaterial, in: Capsule())
                    .padding(6)
            }
        }
    }
}
