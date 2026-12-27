import SwiftUI

/// Color of the hover ring and glow, like the accent colors in System Settings.
enum PreviewAccent: String, CaseIterable, Identifiable, Sendable {
    case system, blue, purple, pink, red, orange, yellow, green, graphite

    var id: Self { self }

    var color: Color {
        switch self {
        case .system: .accentColor
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .graphite: .gray
        }
    }

    var title: String {
        switch self {
        case .system: "Wie im System"
        case .blue: "Blau"
        case .purple: "Lila"
        case .pink: "Rosa"
        case .red: "Rot"
        case .orange: "Orange"
        case .yellow: "Gelb"
        case .green: "Grün"
        case .graphite: "Graphit"
        }
    }
}

/// Which parts of the preview are shown.
struct PreviewElements: Equatable, Sendable {
    /// App icon, name and „Alle minimieren“ / „Alle schließen“ on top.
    var showsHeader = true
    /// The number of windows next to the app name.
    var showsWindowCount = true
    /// The window title on each card.
    var showsTitles = true
    /// Close, minimize and full screen on each card.
    var showsTrafficLights = true
}
