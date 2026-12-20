<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Snapline">
</p>

<h1 align="center">Snapline</h1>

<p align="center">
  A clean-sheet native macOS shelf for screenshots, clipboard items, web pages, files, app windows, reminders, and an interactive 3D Done Spike.
  <br><br>
  macOS 14 Sonoma or later · Swift, AppKit, SwiftUI, SceneKit, Vision, ScreenCaptureKit, PDFKit &amp; QuickLookThumbnailing
</p>

## Architecture

- **`SnaplineCore`** (pure Foundation, `Sendable`-first, zero UI dependencies):
  - Unified `SnapItem` schema combining captures, notes, code, URLs, meetings, documents, app windows, ideas, reminders, and ephemeral secrets.
  - `AtomicStore` with schema versioning, automatic `.bak` backup rotation, and corruption preservation.
  - `SearchEngine` with diacritic/case-insensitive multi-token AND matching and weighted relevance ranking (title > tag > domain > OCR > body > URL).
  - `URLSanitizer` supporting **7 meeting platforms** (Zoom, Google Meet, Microsoft Teams, Webex, Tencent Meeting, Feishu, Lark) and `obsidian://` deep links.
  - `ArchiveGrouper` supporting **Day, Week, Month, and Tag** grouping.
  - `WorkSchedule` with overnight shifts and 24-hour mode.
  - Transactional `SnaplineStateStore` with multi-step **Undo** across archive, delete, pin, and tag actions.
- **`Snapline`** (macOS app):
  - Floating translucent desktop shelf (`FloatingShelfPanel` + `ShelfOverlayView`) with always-visible mode, vertical height slider (`0–100%`), free horizontal positioning with overlap/z-ordering, and dynamic drag-drop target.
  - Automatic on-device OCR (`Vision`), unified previews (`PDFKit`, `QuickLookThumbnailing`, `AVAssetImageGenerator`, `ImageIO`, `LinkPresentation`), clipboard monitor with private/secret handling, `ScreenCaptureKit` window capture, title-bar drag capture + Accessibility position restore, smart 1-click return (`SourceOpener`), and local notifications (`UNUserNotificationCenter`).
  - Interactive SceneKit **3D Done Spike** (`Spike3DView`) and companion **Workspace Window** (`NavigationSplitView`).
  - **Phase 2 media & productivity tools** (`MediaTools.swift`, `Localization.swift`): inline **Markup** editor (pen, highlighter, arrow, rectangle, ellipse, text stamp), **AVKit Video Trim** with `AVAssetExportSession`, **multi-select** (`Shift`/`Cmd`-click) with floating batch action bar, and native `.lproj` localization (**English, Español, Català, 简体中文**).
- **`ChromeExtension/` & `NativeHost/`**: Manifest V3 extension with `<video>` player auto-crop and atomic stdio native messaging (`app.snapline.capture`).

## Build & Verify

```sh
scripts/build-app.sh release
open build/Snapline.app

swift run --disable-sandbox --sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk --triple arm64-apple-macosx14.0 SnaplineCoreChecks
python3 -m unittest discover -s NativeHost -p 'test_*.py'
node --check ChromeExtension/background.js
node --check ChromeExtension/popup.js
```

## License

MIT © 2026 dOnuT. See [LICENSE](LICENSE).
