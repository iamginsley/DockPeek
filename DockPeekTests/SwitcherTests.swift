import AppKit
import Testing
@testable import DockPeek

@MainActor
struct SwitcherTests {
    let box = ThumbnailSize.medium.box

    @Test func fitsColumnsIntoWidth() {
        let card = SwitcherView.cardWidth(in: box)
        let width = SwitcherView.padding * 2 + card * 3 + SwitcherView.spacing * 2
        #expect(SwitcherView.columns(for: 10, in: box, maxWidth: width) == 3)
        // Never more columns than windows, never fewer than one.
        #expect(SwitcherView.columns(for: 2, in: box, maxWidth: 10_000) == 2)
        #expect(SwitcherView.columns(for: 5, in: box, maxWidth: 10) == 1)
    }

    @Test func splitsItemsIntoRows() {
        let app = NSRunningApplication.current
        let items = (1...7).map { id in
            SwitcherItem(
                window: AppWindow(id: CGWindowID(id), title: "\(id)", size: CGSize(width: 800, height: 600), isMinimized: false, element: nil),
                app: app
            )
        }
        var content = SwitcherContent.empty
        content.items = items
        content.columns = 3
        #expect(content.rows == [[0, 1, 2], [3, 4, 5], [6]])
        content.selection = 6
        #expect(content.selectedItem?.id == 7)
        content.selection = 9
        #expect(content.selectedItem == nil)
    }
}
