import Foundation
import Testing
@testable import DockPeek

struct UpdateTests {
    @Test func parsesVersionsAndTags() {
        #expect(AppVersion("0.2.0")?.components == [0, 2, 0])
        #expect(AppVersion("v1.10")?.components == [1, 10])
        #expect(AppVersion("v2.0.1-beta")?.components == [2, 0, 1])
        #expect(AppVersion("") == nil)
        #expect(AppVersion("v") == nil)
        #expect(AppVersion("1..2") == nil)
        #expect(AppVersion("latest") == nil)
    }

    @Test func comparesNumberByNumber() {
        #expect(v("0.2.0") > v("0.1.9"))
        #expect(v("0.10.0") > v("0.9.0"))
        #expect(v("1.0") == v("1.0.0"))
        #expect(!(v("1.0.0") > v("1.0")))
        #expect(v("1.0.1") > v("1.0"))
    }

    private func v(_ text: String) -> AppVersion {
        AppVersion(text)!
    }

    @Test func readsLatestRelease() throws {
        let json = """
            {
              "tag_name": "v0.2.0",
              "html_url": "https://github.com/iamginsley/DockPeek/releases/tag/v0.2.0",
              "draft": false,
              "prerelease": false,
              "assets": [
                {"name": "Notes.txt", "browser_download_url": "https://example.com/Notes.txt"},
                {"name": "DockPeek.dmg", "browser_download_url": "https://github.com/iamginsley/DockPeek/releases/download/v0.2.0/DockPeek.dmg"}
              ]
            }
            """
        let release = try #require(try UpdateService.release(from: Data(json.utf8), assetName: "DockPeek.dmg"))
        #expect(release.version == AppVersion("0.2.0"))
        #expect(release.downloadURL.lastPathComponent == "DockPeek.dmg")
        #expect(release.pageURL.lastPathComponent == "v0.2.0")
    }

    @Test func ignoresReleaseWithoutDownload() throws {
        let json = """
            {"tag_name": "v0.3.0", "html_url": "https://github.com/x/y/releases/tag/v0.3.0", "assets": []}
            """
        #expect(try UpdateService.release(from: Data(json.utf8), assetName: "DockPeek.dmg") == nil)
    }

    @Test func ignoresPrerelease() throws {
        let json = """
            {"tag_name": "v0.3.0", "html_url": "https://github.com/x/y/releases/tag/v0.3.0", "prerelease": true,
             "assets": [{"name": "DockPeek.dmg", "browser_download_url": "https://example.com/DockPeek.dmg"}]}
            """
        #expect(try UpdateService.release(from: Data(json.utf8), assetName: "DockPeek.dmg") == nil)
    }

    @Test func refusesToReplaceAppOnDiskImage() {
        #expect(!UpdateService.canReplace(URL(filePath: "/Volumes/DockPeek/DockPeek.app")))
    }
}
