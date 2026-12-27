import Foundation
import Security

/// A published DockPeek version with its download.
struct Release: Equatable, Sendable {
    let version: AppVersion
    let downloadURL: URL
    let pageURL: URL
}

enum UpdateError: LocalizedError {
    case badResponse(Int)
    case notInstallable
    case appMissing
    case invalidSignature
    case notNewer
    case toolFailed(String)

    var errorDescription: String? {
        switch self {
        case .badResponse(let status):
            "GitHub antwortet nicht wie erwartet (HTTP \(status))."
        case .notInstallable:
            "DockPeek kann sich hier nicht selbst ersetzen. Lege die App in den Ordner „Programme“."
        case .appMissing:
            "Das Update enthält keine DockPeek-App."
        case .invalidSignature:
            "Das Update ist nicht vom Entwickler signiert und wurde nicht installiert."
        case .notNewer:
            "Das Update ist nicht neuer als die installierte Version."
        case .toolFailed(let tool):
            "\(tool) ist fehlgeschlagen."
        }
    }
}

/// Finds new DockPeek versions in the project's GitHub releases and installs them: download the
/// DMG, check that the app inside is signed with the developer's Developer ID, replace this app.
enum UpdateService {
    /// Where updates come from and whose signature they need, read from Info.plist.
    struct Configuration: Sendable {
        /// `owner/name` on GitHub.
        let repository: String
        /// File name of the release asset, e.g. `DockPeek.dmg`.
        let assetName: String
        let teamID: String
        let bundleIdentifier: String
        let currentVersion: AppVersion?

        init?(bundle: Bundle) {
            guard let info = bundle.infoDictionary,
                  let repository = info["DockPeekUpdateRepository"] as? String, !repository.isEmpty,
                  let assetName = info["DockPeekUpdateAsset"] as? String, !assetName.isEmpty,
                  let teamID = info["DockPeekTeamID"] as? String, !teamID.isEmpty,
                  let bundleIdentifier = bundle.bundleIdentifier
            else { return nil }
            self.repository = repository
            self.assetName = assetName
            self.teamID = teamID
            self.bundleIdentifier = bundleIdentifier
            currentVersion = (info["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init)
        }
    }

    // MARK: - Check

    /// The newest published release, or nil if there is none with the app's download.
    static func latestRelease(_ configuration: Configuration) async throws -> Release? {
        guard let url = URL(string: "https://api.github.com/repos/\(configuration.repository)/releases/latest") else {
            return nil
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("DockPeek/\(configuration.currentVersion?.description ?? "0")", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return nil }
        guard status == 200 else { throw UpdateError.badResponse(status) }
        return try release(from: data, assetName: configuration.assetName)
    }

    /// Reads a release from GitHub's `releases/latest` answer.
    static func release(from data: Data, assetName: String) throws -> Release? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let release = try decoder.decode(GitHubRelease.self, from: data)
        guard release.draft != true, release.prerelease != true,
              let version = AppVersion(release.tagName),
              let asset = release.assets.first(where: { $0.name == assetName })
        else { return nil }
        return Release(version: version, downloadURL: asset.browserDownloadUrl, pageURL: release.htmlUrl)
    }

    private struct GitHubRelease: Decodable {
        let tagName: String
        let htmlUrl: URL
        let draft: Bool?
        let prerelease: Bool?
        let assets: [Asset]

        struct Asset: Decodable {
            let name: String
            let browserDownloadUrl: URL
        }
    }

    // MARK: - Install

    /// Whether the app at `appURL` may replace itself: not run from a DMG or a translocated copy,
    /// and its folder is writable.
    static func canReplace(_ appURL: URL) -> Bool {
        let path = appURL.path
        let files = FileManager.default
        return !path.hasPrefix("/Volumes/")
            && !path.contains("/AppTranslocation/")
            && files.isWritableFile(atPath: path)
            && files.isWritableFile(atPath: appURL.deletingLastPathComponent().path)
    }

    /// Downloads `release`, checks the app in it and puts it in place of the app at `appURL`.
    static func install(_ release: Release, configuration: Configuration, over appURL: URL) async throws {
        guard canReplace(appURL) else { throw UpdateError.notInstallable }
        let files = FileManager.default
        let work = files.temporaryDirectory.appending(path: "DockPeekUpdate-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }

        let (download, response) = try await URLSession.shared.download(from: release.downloadURL)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            try? files.removeItem(at: download)
            throw UpdateError.badResponse(status)
        }
        let dmg = work.appending(path: configuration.assetName)
        try files.moveItem(at: download, to: dmg)

        let mountPoint = work.appending(path: "mount", directoryHint: .isDirectory)
        try files.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        try await run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mountPoint.path])

        let staged: URL
        do {
            let newApp = try app(in: mountPoint, configuration: configuration)
            try verify(newApp, configuration: configuration)
            staged = try stage(newApp, nextTo: appURL)
        } catch {
            try? await run("/usr/bin/hdiutil", ["detach", mountPoint.path, "-force"])
            throw error
        }
        try? await run("/usr/bin/hdiutil", ["detach", mountPoint.path, "-force"])
        defer { try? files.removeItem(at: staged.deletingLastPathComponent()) }

        // Checked again after the copy, right before it replaces the running app.
        try verify(staged, configuration: configuration)
        _ = try files.replaceItemAt(appURL, withItemAt: staged)
    }

    /// The app in the mounted DMG that has DockPeek's bundle identifier and a newer version.
    private static func app(in folder: URL, configuration: Configuration) throws -> URL {
        let items = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        guard let app = items.first(where: {
            $0.pathExtension == "app" && Bundle(url: $0)?.bundleIdentifier == configuration.bundleIdentifier
        }) else { throw UpdateError.appMissing }
        let version = (Bundle(url: app)?.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init)
        if let version, let current = configuration.currentVersion, version > current {
            return app
        }
        throw UpdateError.notNewer
    }

    /// Copies the new app next to the installed one (same volume), so the swap is a rename.
    private static func stage(_ app: URL, nextTo appURL: URL) throws -> URL {
        let folder = try FileManager.default.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: appURL, create: true
        )
        let copy = folder.appending(path: appURL.lastPathComponent, directoryHint: .isDirectory)
        try FileManager.default.copyItem(at: app, to: copy)
        return copy
    }

    /// Accepts only an intact app signed with the developer's Developer ID Application certificate.
    static func verify(_ app: URL, configuration: Configuration) throws {
        let requirementText = """
            anchor apple generic and identifier "\(configuration.bundleIdentifier)" \
            and certificate 1[field.1.2.840.113635.100.6.2.6] \
            and certificate leaf[field.1.2.840.113635.100.6.1.13] \
            and certificate leaf[subject.OU] = "\(configuration.teamID)"
            """
        var requirement: SecRequirement?
        var code: SecStaticCode?
        guard SecRequirementCreateWithString(requirementText as CFString, [], &requirement) == errSecSuccess,
              let requirement,
              SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess,
              let code
        else { throw UpdateError.invalidSignature }
        let flags = SecCSFlags(rawValue: UInt32(kSecCSCheckAllArchitectures) | UInt32(kSecCSCheckNestedCode) | UInt32(kSecCSStrictValidate))
        guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw UpdateError.invalidSignature
        }
    }

    /// Runs a command-line tool off the main thread.
    private static func run(_ tool: String, _ arguments: [String]) async throws {
        try await Task.detached {
            let process = Process()
            process.executableURL = URL(filePath: tool)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw UpdateError.toolFailed(URL(filePath: tool).lastPathComponent)
            }
        }.value
    }
}
