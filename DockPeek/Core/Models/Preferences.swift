import CoreGraphics
import Foundation
import Observation

/// Size of the thumbnails in the preview.
enum ThumbnailSize: String, CaseIterable, Identifiable, Sendable {
    case small, medium, large

    var id: Self { self }

    /// Largest thumbnail, in points.
    var box: CGSize {
        switch self {
        case .small: CGSize(width: 160, height: 100)
        case .medium: CGSize(width: 220, height: 140)
        case .large: CGSize(width: 320, height: 200)
        }
    }

    var title: String {
        switch self {
        case .small: "Klein"
        case .medium: "Mittel"
        case .large: "Groß"
        }
    }
}

/// The material of the preview panel.
enum PreviewStyle: String, CaseIterable, Identifiable, Sendable {
    /// Liquid Glass that bends and tints the desktop behind it.
    case glass
    /// A calm, blurred material with more contrast.
    case frosted
    /// Clear Liquid Glass: the most see-through.
    case clear

    var id: Self { self }

    var title: String {
        switch self {
        case .glass: "Liquid Glass"
        case .frosted: "Milchglas"
        case .clear: "Klar"
        }
    }
}

/// All user settings, stored in UserDefaults. Every feature has its own switch.
@MainActor
@Observable
final class Preferences {
    /// Window previews when hovering a Dock icon.
    var isPreviewEnabled: Bool { didSet { save(isPreviewEnabled, Key.preview) } }
    /// Seconds the pointer rests on an icon before the first preview appears.
    var previewDelay: Double { didSet { save(previewDelay, Key.delay) } }
    var thumbnailSize: ThumbnailSize { didSet { save(thumbnailSize.rawValue, Key.size) } }
    var previewStyle: PreviewStyle { didSet { save(previewStyle.rawValue, Key.style) } }
    var previewAccent: PreviewAccent { didSet { save(previewAccent.rawValue, Key.accent) } }
    var showsHeader: Bool { didSet { save(showsHeader, Key.header) } }
    var showsWindowCount: Bool { didSet { save(showsWindowCount, Key.windowCount) } }
    var showsTitles: Bool { didSet { save(showsTitles, Key.titles) } }
    var showsTrafficLights: Bool { didSet { save(showsTrafficLights, Key.trafficLights) } }
    /// Refreshes the thumbnails about once a second while the preview is open.
    var isLivePreviewEnabled: Bool { didSet { save(isLivePreviewEnabled, Key.livePreview) } }
    /// Hovering a thumbnail shows only that window and frosts everything else.
    var isPeekEnabled: Bool { didSet { save(isPeekEnabled, Key.peek) } }
    /// Captures the front app's windows now and then, so minimized windows keep their content.
    var isBackgroundCaptureEnabled: Bool { didSet { save(isBackgroundCaptureEnabled, Key.backgroundCapture) } }
    /// Clicking the Dock icon of the app in front minimizes its front window.
    var isClickToMinimizeEnabled: Bool { didSet { save(isClickToMinimizeEnabled, Key.clickToMinimize) } }
    /// Middle-clicking a thumbnail closes that window.
    var isMiddleClickCloseEnabled: Bool { didSet { save(isMiddleClickCloseEnabled, Key.middleClick) } }
    /// Scrolling on a Dock icon brings the app's windows forward one after the other.
    var isScrollToSwitchEnabled: Bool { didSet { save(isScrollToSwitchEnabled, Key.scrollToSwitch) } }
    /// Looks for new versions on GitHub and installs them without asking.
    var isAutoUpdateEnabled: Bool { didSet { save(isAutoUpdateEnabled, Key.autoUpdate) } }

    static let delayRange: ClosedRange<Double> = 0...1

    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        static let preview = "previewEnabled"
        static let delay = "previewDelay"
        static let size = "thumbnailSize"
        static let style = "previewStyle"
        static let accent = "previewAccent"
        static let header = "showsHeader"
        static let windowCount = "showsWindowCount"
        static let titles = "showsTitles"
        static let trafficLights = "showsTrafficLights"
        static let livePreview = "livePreviewEnabled"
        static let scrollToSwitch = "scrollToSwitchEnabled"
        static let peek = "peekEnabled"
        static let backgroundCapture = "backgroundCaptureEnabled"
        static let clickToMinimize = "clickToMinimizeEnabled"
        static let middleClick = "middleClickCloseEnabled"
        static let autoUpdate = "autoUpdateEnabled"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isPreviewEnabled = defaults.object(forKey: Key.preview) as? Bool ?? true
        previewDelay = (defaults.object(forKey: Key.delay) as? Double ?? 0.2).clamped(to: Self.delayRange)
        thumbnailSize = defaults.string(forKey: Key.size).flatMap(ThumbnailSize.init) ?? .medium
        previewStyle = defaults.string(forKey: Key.style).flatMap(PreviewStyle.init) ?? .glass
        previewAccent = defaults.string(forKey: Key.accent).flatMap(PreviewAccent.init) ?? .system
        showsHeader = defaults.object(forKey: Key.header) as? Bool ?? true
        showsWindowCount = defaults.object(forKey: Key.windowCount) as? Bool ?? true
        showsTitles = defaults.object(forKey: Key.titles) as? Bool ?? true
        showsTrafficLights = defaults.object(forKey: Key.trafficLights) as? Bool ?? true
        isLivePreviewEnabled = defaults.object(forKey: Key.livePreview) as? Bool ?? true
        isPeekEnabled = defaults.object(forKey: Key.peek) as? Bool ?? true
        isBackgroundCaptureEnabled = defaults.object(forKey: Key.backgroundCapture) as? Bool ?? true
        isClickToMinimizeEnabled = defaults.object(forKey: Key.clickToMinimize) as? Bool ?? true
        isMiddleClickCloseEnabled = defaults.object(forKey: Key.middleClick) as? Bool ?? true
        isScrollToSwitchEnabled = defaults.object(forKey: Key.scrollToSwitch) as? Bool ?? true
        isAutoUpdateEnabled = defaults.object(forKey: Key.autoUpdate) as? Bool ?? true
    }

    var previewElements: PreviewElements {
        PreviewElements(
            showsHeader: showsHeader,
            showsWindowCount: showsWindowCount,
            showsTitles: showsTitles,
            showsTrafficLights: showsTrafficLights
        )
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
