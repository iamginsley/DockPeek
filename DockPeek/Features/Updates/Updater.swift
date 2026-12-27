import Foundation
import Observation

/// Looks for a new DockPeek version shortly after launch and then every few hours. With
/// „Automatisch aktualisieren“ on, it installs the update right away and restarts DockPeek.
@MainActor
@Observable
final class Updater {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(AppVersion)
        case installing
        case failed(String)
    }

    static let launchDelay: Duration = .seconds(60)
    static let checkInterval: TimeInterval = 6 * 60 * 60

    /// Debug builds never replace themselves.
    static var canInstall: Bool {
        #if DEBUG
        false
        #else
        true
        #endif
    }

    private(set) var state = State.idle

    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let configuration: UpdateService.Configuration?
    @ObservationIgnored private var release: Release?
    @ObservationIgnored private var timer: Timer?

    init(preferences: Preferences, bundle: Bundle = .main) {
        self.preferences = preferences
        configuration = UpdateService.Configuration(bundle: bundle)
    }

    var isBusy: Bool {
        state == .checking || state == .installing
    }

    func start() {
        guard Self.canInstall, timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: Self.checkInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkAutomatically() }
        }
        Task { [weak self] in
            try? await Task.sleep(for: Self.launchDelay)
            self?.checkAutomatically()
        }
    }

    /// From the settings: shows what it finds and waits for „Installieren“.
    func checkNow() {
        guard !isBusy else { return }
        Task { await check(installing: false) }
    }

    func installNow() {
        guard !isBusy, let release else { return }
        Task { await install(release) }
    }

    private func checkAutomatically() {
        guard preferences.isAutoUpdateEnabled, !isBusy else { return }
        Task { await check(installing: true) }
    }

    private func check(installing: Bool) async {
        guard let configuration else {
            state = .failed("Updates sind in diesem Build nicht eingerichtet.")
            return
        }
        state = .checking
        do {
            guard let release = try await UpdateService.latestRelease(configuration),
                  let current = configuration.currentVersion,
                  release.version > current
            else {
                state = .upToDate
                return
            }
            log.info("Update available: \(release.version.description, privacy: .public)")
            self.release = release
            state = .available(release.version)
            if installing { await install(release) }
        } catch {
            log.error("Update check failed: \(error.localizedDescription, privacy: .public)")
            state = .failed(error.localizedDescription)
        }
    }

    private func install(_ release: Release) async {
        guard Self.canInstall else {
            state = .failed("Debug-Builds aktualisieren sich nicht selbst.")
            return
        }
        guard let configuration else { return }
        state = .installing
        do {
            try await UpdateService.install(release, configuration: configuration, over: Bundle.main.bundleURL)
            log.info("Installed \(release.version.description, privacy: .public), restarting")
            RelaunchService.relaunch()
        } catch {
            log.error("Update failed: \(error.localizedDescription, privacy: .public)")
            state = .failed(error.localizedDescription)
        }
    }
}
