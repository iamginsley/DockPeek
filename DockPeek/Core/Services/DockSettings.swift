import CoreFoundation
import CoreGraphics

/// Reads the Dock's own settings (System Settings → Desktop & Dock).
enum DockSettings {
    private static let domain = "com.apple.dock"

    /// How large the icon under the pointer grows with „Vergrößerung“ on, in points, or nil
    /// when magnification is off.
    static var magnifiedIconSize: CGFloat? {
        // The Dock writes its settings itself; pick up changes made since the last read.
        let domain = Self.domain as CFString
        CFPreferencesAppSynchronize(domain)
        let isMagnified = CFPreferencesCopyAppValue("magnification" as CFString, domain) as? Bool
        guard isMagnified == true else { return nil }
        let size = CFPreferencesCopyAppValue("largesize" as CFString, domain) as? Double
        return CGFloat(size ?? 128)
    }
}
