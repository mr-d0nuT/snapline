import AppKit
import SnaplineCore

/// One-click return engine that resolves the best native action for any `SnapItem`:
/// meeting deep link, browser URL, Obsidian note, Typora file via Spotlight,
/// Preview for images, default app for documents, or app activation/relaunch.
enum SourceOpener {
    @MainActor
    static func open(_ item: SnapItem, previewURL: URL?) {
        // 1. Meeting links let macOS route universal links to native Zoom/Teams/Meet apps.
        if item.meetingPlatform != nil,
           let raw = item.webURLString,
           let url = URLSanitizer.parseWebURL(raw) {
            NSWorkspace.shared.open(url)
            return
        }

        // 2. Images & screenshots open directly in Preview when available.
        if item.kind == .screenshot || item.kind == .image {
            let target = item.fileURL ?? previewURL
            if let target, FileManager.default.fileExists(atPath: target.path) {
                if let previewApp = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview") {
                    NSWorkspace.shared.open([target], withApplicationAt: previewApp, configuration: NSWorkspace.OpenConfiguration())
                } else {
                    NSWorkspace.shared.open(target)
                }
                return
            }
        }

        // 3. Explicit source target.
        switch item.source {
        case .web(let raw):
            if let url = URLSanitizer.parseResumeURL(raw) {
                NSWorkspace.shared.open(url)
                return
            }
        case .file(let path), .document(let path, _):
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: url.path) {
                NSWorkspace.shared.open(url)
                return
            }
        case .appWindow(let bundleID, _, let resumeURL):
            if let resumeURL, let url = URLSanitizer.parseResumeURL(resumeURL) {
                NSWorkspace.shared.open(url)
                return
            }
            if let deep = deriveObsidianDeepLink(bundleID: bundleID, windowTitle: item.title) {
                NSWorkspace.shared.open(deep)
                return
            }
            if bundleID == "abnerworks.Typora", let doc = findTyporaDocument(title: item.title) {
                openWithAppleScript(file: doc, appName: "Typora")
                return
            }
            activateOrLaunch(bundleID: bundleID)
            return
        case .none:
            break
        }

        if let previewURL, FileManager.default.fileExists(atPath: previewURL.path) {
            NSWorkspace.shared.open(previewURL)
        }
    }

    static func deriveObsidianDeepLink(bundleID: String, windowTitle: String) -> URL? {
        guard bundleID == "md.obsidian" else { return nil }
        let parts = windowTitle.components(separatedBy: " - ")
        guard parts.count >= 3 else { return nil }
        let note = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let vault = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty, !vault.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "obsidian"
        components.host = "open"
        components.queryItems = [
            URLQueryItem(name: "vault", value: vault),
            URLQueryItem(name: "file", value: note)
        ]
        return components.url
    }

    private static func findTyporaDocument(title: String) -> URL? {
        var name = title
            .replacingOccurrences(of: " — Typora", with: "")
            .replacingOccurrences(of: " - Typora", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "●•* \t"))
        guard !name.isEmpty else { return nil }
        if !name.lowercased().hasSuffix(".md") && !name.lowercased().hasSuffix(".markdown") {
            name += ".md"
        }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = ["-name", name]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        process.waitUntilExit()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let matches = output.split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
        return matches.max {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a < b
        }
    }

    private static func openWithAppleScript(file: URL, appName: String) {
        let escaped = file.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let source = "tell application \"\(appName)\" to open POSIX file \"\(escaped)\"\ntell application \"\(appName)\" to activate"
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
    }

    private static func activateOrLaunch(bundleID: String) {
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            running.unhide()
            running.activate(options: [.activateAllWindows])
            return
        }
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
