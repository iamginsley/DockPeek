# DockPeek

Menu bar app for macOS that brings the Windows taskbar's window previews to the Dock: hover over an app icon and DockPeek shows all of that app's windows as thumbnails. Click one to bring it forward (minimized windows are restored), × or a middle-click closes it. Clicking the Dock icon of the app already in front minimizes its front window, like the Windows taskbar.

## How it works

- `DockObserver` watches the Dock through Accessibility. The Dock marks the icon under the pointer as the selected child of its icon list and posts `kAXSelectedChildrenChangedNotification`, so there is no mouse polling while idle.
- `WindowService` lists the app's standard windows (`kAXWindowsAttribute`, current Space, minimized included) and maps them to window server IDs with `_AXUIElementGetWindow`.
- `ThumbnailService` captures thumbnails with ScreenCaptureKit and keeps the last image per window, so minimized windows still show their content once seen.
- `PreviewPanel` is a non-activating, borderless panel above the Dock level; the app in front keeps focus. While it is visible a 30 Hz timer hides it once the pointer has left the icon and the panel for 250 ms; any click elsewhere dismisses it.
- `ClickToMinimize` watches clicks on the Dock and judges them by the state at press time (app was already in front, window was open), since global mouse events arrive late.
- `ScrollToSwitch` watches scrolling on the Dock: on a running app's icon, each scroll step brings its next (down) or previous (up) open window forward. The order is taken when scrolling starts, since raising a window reorders the app's list; it is read again after 1.2 s without scrolling. Trackpad momentum is ignored.
- Live-Vorschau: while the preview is open, `PreviewViewModel` captures the shown windows again every second, so a playing video moves in its thumbnail.
- `ThumbnailService` also captures the front app's windows every 3 s (setting „Inhalt minimierter Fenster zeigen“), so windows minimized later keep a recent thumbnail.
- `PeekOverlay` (Aero Peek): after resting 0.4 s on a thumbnail, a frosted overlay right below the Dock level covers every screen and shows a full-size snapshot of that window at its real frame. Minimized windows have no place on screen, so they get no peek. macOS has no public API to fade other apps' windows, hence the snapshot.
- `Preferences` holds every setting (UserDefaults); the settings window (⌘,) has a switch per feature, plus thumbnail size and hover delay.
- `PreviewLayout` (pure, unit-tested) finds the Dock edge and places the panel above or beside the icon, kept on screen.

Permissions: **Accessibility** (required; picked up without a restart) and **Screen Recording** (thumbnails; without it the preview shows titles and app icons). Both make the App Sandbox and the Mac App Store impossible, so DockPeek ships signed with Developer ID and notarized.

Known limits of v0.1: windows on other Spaces are not listed (Accessibility only returns the current Space).

## Design

Clean like Apple's own utilities. The preview is one Liquid Glass panel (`glassEffect`) with the app's icon, name and window count on top; „Alle minimieren“ and „Alle schließen“ appear there on hover. Each window is a card with a small title bar: the window title across the card, and on hover the traffic lights (close, minimize, full screen) slide in on the left, with symbols when the pointer is on them, like a real title bar. The hovered card lifts slightly and gets an accent ring with a soft glow; the front window of the active app keeps a quieter ring. The panel fades in while gliding a few points away from the Dock. Accent color (Vorschau → Akzentfarbe: wie im System or one of eight colors) tints the hover ring and glow. Header, window count, titles and the traffic lights can each be turned off (Vorschau → Elemente). Its material is a setting (Vorschau → Material): Liquid Glass (default), Milchglas (`regularMaterial`, more contrast) or Klar (clear Liquid Glass). Colors are system colors; accent is system blue.

## Project structure

```
DockPeek/
  App/                 app entry, MenuBarExtra
  Core/Models/         AppWindow, DockItem, Preferences, PreviewLayout (pure logic)
  Core/Services/       Accessibility helpers, Dock observer, windows, thumbnails, permissions, login item
  Core/Demo/           sample windows for -DockPeekDemo (Debug only)
  Features/Preview/    preview panel, view, view model, Aero Peek overlay
  Features/Settings/   menu bar panel, settings window, shared view model
  Resources/           assets, Info.plist, privacy manifest
DockPeekTests/         layout tests
docs/                  privacy policy, logo
site/                  website (GitHub Pages): landing page with an interactive Dock demo, download, privacy, imprint
scripts/               publish-site.sh, make-dmg.sh
```

## Icon

`DockPeek/Resources/AppIcon.icon` (Icon Composer): three windows fanning out of a Dock icon on graphite, as layered SVGs (back windows, front window, Dock icon); glass, dark and tinted variants come from the system. A flat version for the website is `docs/logo.svg`.

## Website

`site/` is published to https://iamginsley.github.io/DockPeek/ from the `gh-pages` branch: merge site changes, then run `scripts/publish-site.sh` on main. The download page fetches the latest release from the GitHub API and shows „Bald verfügbar“ until a release with `DockPeek.dmg` exists. Preview locally with `python3 -m http.server --directory site`.

## Build

```sh
xcodegen generate
open DockPeek.xcodeproj
```

Tests: `xcodebuild -project DockPeek.xcodeproj -scheme DockPeek test`

Updates: DockPeek checks `api.github.com/repos/iamginsley/DockPeek/releases/latest` a minute after launch and every 6 hours (Release builds only). If the release is newer and has a `DockPeek.dmg` asset, it downloads the DMG, checks that the app inside has DockPeek's bundle identifier, a higher version and a valid Developer ID signature of team 2567P974L9, replaces the installed app and restarts. „Automatisch aktualisieren“ (Allgemein → Updates) turns this off; „Nach Updates suchen“ checks by hand. Repository, asset name and team come from Info.plist (`DockPeekUpdateRepository`, `DockPeekUpdateAsset`, `DockPeekTeamID`). An update can only replace an app the user may write (e.g. in /Applications), not one run from the DMG.

Release DMG: `scripts/make-dmg.sh` archives a Release build, exports it signed with Developer ID, packs `build/DockPeek.dmg` (with an Applications link), signs, notarizes and staples it. It needs a „Developer ID Application“ certificate of team 2567P974L9 and once `xcrun notarytool store-credentials DockPeek --apple-id <Apple-ID> --team-id 2567P974L9`. `--skip-notarize` builds without notarization (for a local test only). Attach the DMG to a GitHub release named `DockPeek.dmg`, and the download page picks it up.

Debug launch flags: `-DockPeekDemo` shows sample previews above the bottom center of the main screen; `-DockPeekSettings <general|preview|clicks>` opens the settings on that page; `-DockPeekDump <bundle id>` logs the windows DockPeek sees for that app.
