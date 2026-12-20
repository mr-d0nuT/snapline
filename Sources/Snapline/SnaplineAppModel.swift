import AppKit
import Combine
import SnaplineCore
import SwiftUI
import UniformTypeIdentifiers

enum WorkspaceTab: String, CaseIterable, Identifiable {
    case shelf, list, archive, spike
    var id: String { rawValue }

    var label: String {
        switch self {
        case .shelf: return "Shelf"
        case .list: return "List"
        case .archive: return "Archive"
        case .spike: return "Done Spike"
        }
    }

    var symbol: String {
        switch self {
        case .shelf: return "line.horizontal.3"
        case .list: return "checklist"
        case .archive: return "archivebox"
        case .spike: return "pin.fill"
        }
    }
}

enum ShelfFilter: String, CaseIterable, Identifiable {
    case all, captures, pages, windows, reminders
    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "All"
        case .captures: return "Captures"
        case .pages: return "Pages"
        case .windows: return "Windows"
        case .reminders: return "Reminders"
        }
    }

    func matches(_ item: SnapItem) -> Bool {
        switch self {
        case .all: return true
        case .captures: return [.screenshot, .recording, .image, .note, .code, .secret].contains(item.kind)
        case .pages: return [.webPage, .meeting, .document].contains(item.kind)
        case .windows: return item.kind == .appWindow
        case .reminders: return item.reminder != nil || item.kind == .reminder
        }
    }
}

@MainActor
final class SnaplineAppModel: ObservableObject {
    @Published private(set) var items: [SnapItem] = []
    @Published private(set) var tags: [TagCategory] = []
    @Published private(set) var schedule: WorkSchedule = WorkSchedule()
    @Published private(set) var ephemeralSecrets: [SnapItem] = []

    @Published var selectedTab: WorkspaceTab = .shelf
    @Published var searchQuery = ""
    @Published var activeFilter: ShelfFilter = .all
    @Published var archiveGrouping: ArchiveGrouping = .day

    @Published var alwaysVisible: Bool {
        didSet { UserDefaults.standard.set(alwaysVisible, forKey: "snapline.alwaysVisible"); onLayoutChange?() }
    }
    @Published var verticalPosition: Double {
        didSet {
            let clamped = ShelfGeometry.clampNormalized(verticalPosition)
            if clamped != verticalPosition { verticalPosition = clamped; return }
            UserDefaults.standard.set(verticalPosition, forKey: "snapline.verticalPosition")
            onLayoutChange?()
        }
    }
    @Published var darkAppearance: Bool? {
        didSet {
            if let darkAppearance {
                UserDefaults.standard.set(darkAppearance, forKey: "snapline.darkAppearance")
            } else {
                UserDefaults.standard.removeObject(forKey: "snapline.darkAppearance")
            }
        }
    }

    @Published var shelfVisible = false
    @Published var externalDragActive = false
    @Published var externalDragHighlighted = false
    @Published var draggingItemID: UUID?
    @Published var statusBanner: String?
    @Published var errorBanner: String?
    @Published var language: SnapLanguage {
        didSet { SnapLanguage.current = language }
    }
    @Published var selectedIDs: Set<UUID> = []
    @Published var markupItem: SnapItem?
    @Published var trimItem: SnapItem?

    @Published var showAddSheet = false
    @Published var showSettingsSheet = false
    @Published var showWindowPicker = false
    @Published var showChromeGuide = false
    @Published var editingItem: SnapItem?
    @Published private(set) var now = Date()

    var cardHitRects: [UUID: CGRect] = [:]
    var dropTargetRect: CGRect = .zero
    var onLayoutChange: (() -> Void)?
    var onRevealShelf: (() -> Void)?
    var onOpenWorkspace: ((WorkspaceTab?) -> Void)?

    let dataDirectory: URL
    let previewsDirectory: URL
    let inboxDirectory: URL
    private let store: SnaplineStateStore?
    private var secretValues: [UUID: String] = [:]
    private var previewCache: [String: NSImage] = [:]
    private var inboxTimer: Timer?
    private var clockTimer: Timer?
    private var bannerTimer: Timer?

    init(dataDirectory: URL? = nil) {
        let base = dataDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Snapline", isDirectory: true)
        self.dataDirectory = base
        self.previewsDirectory = base.appendingPathComponent("Previews", isDirectory: true)
        self.inboxDirectory = base.appendingPathComponent("Inbox", isDirectory: true)

        self.language = SnapLanguage.current
        self.alwaysVisible = UserDefaults.standard.bool(forKey: "snapline.alwaysVisible")
        self.verticalPosition = ShelfGeometry.clampNormalized(
            UserDefaults.standard.object(forKey: "snapline.verticalPosition") as? Double ?? 0
        )
        if UserDefaults.standard.object(forKey: "snapline.darkAppearance") != nil {
            self.darkAppearance = UserDefaults.standard.bool(forKey: "snapline.darkAppearance")
        }

        try? FileManager.default.createDirectory(at: previewsDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: inboxDirectory, withIntermediateDirectories: true)

        do {
            let created = try SnaplineStateStore(directory: base)
            self.store = created
            syncFromStore()
        } catch {
            self.store = nil
            self.errorBanner = error.localizedDescription
        }

        NotificationService.sync(items: items)
        startTimers()
    }

    var canUndo: Bool { store?.canUndo ?? false }

    var activeItems: [SnapItem] {
        ephemeralSecrets + items.filter { $0.state == .active }
    }

    var filteredActiveItems: [SnapItem] {
        let subset = activeItems.filter { activeFilter.matches($0) }
        return SearchEngine.filterAndRank(subset, query: searchQuery, tags: tags)
    }

    var archivedItems: [SnapItem] {
        let base = items.filter { $0.state == .archived }
            .sorted { ($0.archivedAt ?? .distantPast) > ($1.archivedAt ?? .distantPast) }
        return SearchEngine.filterAndRank(base, query: searchQuery, tags: tags)
    }

    var archiveBuckets: [ArchiveBucket] {
        ArchiveGrouper.group(items: archivedItems, by: archiveGrouping, tags: tags)
    }

    var spikeEligibleItems: [SnapItem] {
        store?.spikeEligibleItems(at: now) ?? []
    }

    var spikedItems: [SnapItem] {
        store?.spikedItems(at: now) ?? []
    }

    var offSpikeItems: [SnapItem] {
        store?.offSpikeItems(at: now) ?? []
    }

    var colorScheme: ColorScheme? {
        guard let darkAppearance else { return nil }
        return darkAppearance ? .dark : .light
    }

    // MARK: Previews

    func previewURL(for item: SnapItem) -> URL? {
        guard let filename = item.previewFilename else { return nil }
        return previewsDirectory.appendingPathComponent(filename)
    }

    func previewImage(for item: SnapItem) -> NSImage? {
        guard let filename = item.previewFilename else { return nil }
        if let cached = previewCache[filename] { return cached }
        let url = previewsDirectory.appendingPathComponent(filename)
        guard let image = NSImage(contentsOf: url) else { return nil }
        previewCache[filename] = image
        return image
    }

    func tag(for item: SnapItem) -> TagCategory? {
        guard let id = item.tagID else { return nil }
        return tags.first { $0.id == id }
    }

    private func writePreview(_ pngData: Data) -> String? {
        let normalized = ThumbnailService.normalizePNG(pngData) ?? pngData
        let name = "\(UUID().uuidString).png"
        let target = previewsDirectory.appendingPathComponent(name)
        guard (try? normalized.write(to: target, options: .atomic)) != nil else { return nil }
        return name
    }

    // MARK: Mutations

    func addNoteOrIdea(title: String, body: String = "", kind: SnapKind = .idea, urlString: String? = nil, reminderAt: Date? = nil, tagID: UUID? = nil) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let normalizedURL = urlString.flatMap { URLSanitizer.parseWebURL($0)?.absoluteString }
        let resolvedKind: SnapKind = {
            if let normalizedURL, URLSanitizer.detectMeeting(normalizedURL) != nil { return .meeting }
            if normalizedURL != nil && kind == .idea { return .webPage }
            if reminderAt != nil && kind == .idea { return .reminder }
            return kind
        }()
        let source: SourceTarget = normalizedURL.map { .web(url: $0) } ?? .none
        let reminder = reminderAt.map { ReminderInfo(fireAt: $0) }
        let item = SnapItem(
            title: cleanTitle,
            body: body,
            kind: resolvedKind,
            source: source,
            tagID: tagID,
            reminder: reminder,
            layout: SpatialLayout(x: ShelfGeometry.defaultPosition(index: 0, count: max(1, activeItems.count + 1)), tilt: Double.random(in: -2...2))
        )
        perform {
            let saved = try store?.add(item)
            if let saved {
                NotificationService.schedule(saved)
                if let normalizedURL, let parsed = URLSanitizer.parseWebURL(normalizedURL) {
                    Task { await self.enrichWebPreview(for: saved.id, url: parsed) }
                }
            }
        }
        toast("Hung “\(cleanTitle)”")
    }

    func addSecret(_ text: String, lifetime: TimeInterval = 45) {
        let secretItem = SnapItem(
            title: "Password",
            body: "Hidden clipboard secret (auto-expires)",
            kind: .secret,
            layout: SpatialLayout(x: 0.5)
        )
        secretValues[secretItem.id] = text
        ephemeralSecrets.insert(secretItem, at: 0)
        toast("Secret held briefly in memory")
        DispatchQueue.main.asyncAfter(deadline: .now() + lifetime) { [weak self] in
            self?.ephemeralSecrets.removeAll { $0.id == secretItem.id }
            self?.secretValues.removeValue(forKey: secretItem.id)
        }
    }

    func importFile(_ url: URL, kindOverride: SnapKind? = nil) {
        let ext = url.pathExtension.lowercased()
        let isVideo = ThumbnailService.videoExtensions.contains(ext)
        let isImage = ["png", "jpg", "jpeg", "heic", "heif", "gif", "webp", "tiff", "tif", "bmp"].contains(ext)
        let kind: SnapKind = kindOverride ?? (isVideo ? .recording : (isImage ? .image : .document))

        Task {
            let previewData = await ThumbnailService.generatePreviewPNG(for: url)
            let previewName = previewData.flatMap { self.writePreview($0) }
            let item = SnapItem(
                title: url.deletingPathExtension().lastPathComponent,
                kind: kind,
                source: .file(path: url.path),
                previewFilename: previewName,
                layout: SpatialLayout(x: Double.random(in: 0.25...0.75), tilt: Double.random(in: -2...2))
            )
            self.perform {
                try self.store?.add(item)
            }
            if let previewData, (kind == .image || kind == .screenshot || ext == "pdf") {
                let text = await OCRService.extractText(from: previewData)
                if !text.isEmpty {
                    self.perform { try self.store?.updateOCRText(for: item.id, text: text) }
                }
            }
            self.toast("Added \(url.lastPathComponent)")
        }
    }

    func importImageData(_ pngData: Data, title: String = "Clipboard Image", kind: SnapKind = .image) {
        let previewName = writePreview(pngData)
        let item = SnapItem(
            title: title,
            kind: kind,
            previewFilename: previewName,
            layout: SpatialLayout(x: Double.random(in: 0.25...0.75), tilt: Double.random(in: -2...2))
        )
        perform { try store?.add(item) }
        Task {
            let ocr = await OCRService.extractText(from: pngData)
            if !ocr.isEmpty {
                self.perform { try self.store?.updateOCRText(for: item.id, text: ocr) }
            }
        }
    }

    func importWindow(_ captured: CapturedWindowResult) {
        let previewName = writePreview(captured.pngData)
        let item = SnapItem(
            title: captured.title,
            body: captured.appName,
            kind: .appWindow,
            source: .appWindow(bundleID: captured.bundleID, appName: captured.appName, resumeURL: nil),
            previewFilename: previewName,
            layout: SpatialLayout(x: Double.random(in: 0.25...0.75), tilt: Double.random(in: -1.8...1.8))
        )
        perform { try store?.add(item) }
        Task {
            let ocr = await OCRService.extractText(from: captured.pngData)
            if !ocr.isEmpty {
                self.perform { try self.store?.updateOCRText(for: item.id, text: ocr) }
            }
        }
        toast("Captured \(captured.appName)")
    }

    func updateItem(_ item: SnapItem) {
        perform {
            try store?.update(item)
            NotificationService.schedule(item)
        }
    }

    func placeItem(_ id: UUID, normalizedX: Double) {
        perform { try store?.placeItem(id, normalizedX: normalizedX) }
    }

    func togglePin(_ ids: [UUID], pinned: Bool) {
        perform { try store?.setPinned(ids, pinned: pinned) }
    }

    func togglePin(_ item: SnapItem) {
        perform { try store?.setPinned([item.id], pinned: !item.pinned) }
    }

    func toggleSelection(_ id: UUID) {
        if !selectedIDs.insert(id).inserted {
            selectedIDs.remove(id)
        }
    }

    func selectAllVisible() {
        selectedIDs = Set(filteredActiveItems.map(\.id))
    }

    func clearSelection() {
        selectedIDs.removeAll()
    }

    func replacePreviewImage(for item: SnapItem, with pngData: Data) {
        guard let newPreview = writePreview(pngData) else { return }
        if let old = item.previewFilename {
            previewCache.removeValue(forKey: old)
            try? FileManager.default.removeItem(at: previewsDirectory.appendingPathComponent(old))
        }
        var updated = item
        updated.previewFilename = newPreview
        perform { try store?.update(updated) }
        Task {
            let ocr = await OCRService.extractText(from: pngData)
            self.perform { try self.store?.updateOCRText(for: item.id, text: ocr) }
        }
        toast("Saved markup")
    }

    func replaceVideoFile(for item: SnapItem, with trimmedURL: URL) async {
        let previewData = await ThumbnailService.generatePreviewPNG(for: trimmedURL)
        let newPreview = previewData.flatMap { writePreview($0) }
        if let old = item.previewFilename {
            previewCache.removeValue(forKey: old)
        }
        var updated = item
        updated.source = .file(path: trimmedURL.path)
        if let newPreview { updated.previewFilename = newPreview }
        perform { try store?.update(updated) }
        toast("Saved trimmed video")
    }

    func assignTag(_ tagID: UUID?, to ids: [UUID]) {
        perform { try store?.assignTag(tagID, to: ids) }
    }

    func archive(_ ids: [UUID]) {
        for id in ids {
            NotificationService.cancel(id)
            selectedIDs.remove(id)
        }
        perform { try store?.archive(ids) }
        toast(ids.count == 1 ? "Moved to archive & Done Spike" : "Archived \(ids.count) items")
    }

    func restore(_ ids: [UUID]) {
        perform { try store?.restore(ids) }
        NotificationService.sync(items: items)
        toast("Restored to shelf")
    }

    func delete(_ ids: [UUID]) {
        for id in ids {
            selectedIDs.remove(id)
            if ephemeralSecrets.contains(where: { $0.id == id }) {
                ephemeralSecrets.removeAll { $0.id == id }
                secretValues.removeValue(forKey: id)
            }
            NotificationService.cancel(id)
        }
        perform { try store?.delete(ids) }
        toast(ids.count == 1 ? "Deleted" : "Deleted \(ids.count) items")
    }

    func setSpikeAttached(_ id: UUID, attached: Bool) {
        perform { try store?.setSpikeAttached(id, attached: attached) }
    }

    func moveOnSpike(_ id: UUID, x: Double, y: Double, z: Double) {
        perform { try store?.moveOnSpike(id, x: x, y: y, z: z) }
    }

    func scaleOnSpike(_ id: UUID, scale: Double) {
        perform { try store?.scaleOnSpike(id, scale: scale) }
    }

    func saveTags(_ updated: [TagCategory]) {
        perform { try store?.saveTags(updated) }
    }

    func assignTag(_ tagID: UUID?, to id: UUID) {
        perform { try store?.assignTag(tagID, to: [id]) }
    }

    func updateSchedule(_ next: WorkSchedule) {
        perform { try store?.updateSchedule(next) }
    }

    func undo() {
        perform {
            if try store?.undo() == true {
                NotificationService.sync(items: items)
                toast("Undid last action")
            }
        }
    }

    // MARK: Actions

    func copy(_ item: SnapItem) {
        if item.kind == .secret, let secret = secretValues[item.id] {
            ClipboardMonitor.copyText(secret, markSecret: true)
            toast("Copied secret")
            return
        }
        if let urlString = item.webURLString {
            ClipboardMonitor.copyText(urlString)
            toast("Copied URL")
            return
        }
        if let image = previewImage(for: item) {
            ClipboardMonitor.copyImage(image)
            toast("Copied image")
            return
        }
        ClipboardMonitor.copyText(item.body.isEmpty ? item.title : item.body)
        toast("Copied text")
    }

    func open(_ item: SnapItem) {
        guard item.kind != .secret else { copy(item); return }
        SourceOpener.open(item, previewURL: previewURL(for: item))
    }

    func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { [weak self] raw, _ in
                    let url: URL? = (raw as? URL) ?? (raw as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                    guard let url else { return }
                    Task { @MainActor in self?.importFile(url) }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                accepted = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] data, _ in
                    guard let data else { return }
                    Task { @MainActor in self?.importImageData(data, title: "Dropped Image") }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { [weak self] raw, _ in
                    let url: URL? = (raw as? URL) ?? (raw as? Data).flatMap { String(data: $0, encoding: .utf8) }.flatMap(URL.init(string:))
                    guard let url else { return }
                    Task { @MainActor in
                        self?.addNoteOrIdea(title: url.host ?? url.absoluteString, kind: .webPage, urlString: url.absoluteString)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { [weak self] raw, _ in
                    guard let text = (raw as? String) ?? (raw as? Data).flatMap({ String(data: $0, encoding: .utf8) }) else { return }
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    Task { @MainActor in
                        let title = String(trimmed.components(separatedBy: .newlines).first ?? trimmed).prefix(120)
                        self?.addNoteOrIdea(title: String(title), body: trimmed, kind: .note)
                    }
                }
            }
        }
        return accepted
    }

    // MARK: Internals

    private func enrichWebPreview(for id: UUID, url: URL) async {
        let meta = await ThumbnailService.fetchWebMetadata(for: url)
        guard let current = items.first(where: { $0.id == id }) else { return }
        var copy = current
        if let title = meta.title, !title.isEmpty, copy.title == copy.displayDomain || copy.title == url.host {
            copy.title = title
        }
        if copy.previewFilename == nil, let imagePNG = meta.imagePNG {
            copy.previewFilename = writePreview(imagePNG)
        }
        if copy != current {
            perform { try store?.update(copy) }
        }
    }

    private func drainBrowserInbox() {
        let captures = ChromeBridgeService.drainInbox(in: inboxDirectory)
        guard !captures.isEmpty else { return }
        for entry in captures {
            let cleanTitle = (entry.capture.title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
                ?? URLSanitizer.parseWebURL(entry.capture.url)?.host
                ?? entry.capture.url
            let previewName = entry.pngData.flatMap { writePreview($0) }
            let kind: SnapKind = URLSanitizer.detectMeeting(entry.capture.url) != nil ? .meeting : .webPage
            let item = SnapItem(
                title: cleanTitle,
                kind: kind,
                source: .web(url: entry.capture.url),
                previewFilename: previewName,
                externalID: entry.id,
                layout: SpatialLayout(x: Double.random(in: 0.25...0.75), tilt: Double.random(in: -1.8...1.8))
            )
            perform { try store?.add(item) }
            if let png = entry.pngData {
                Task {
                    let ocr = await OCRService.extractText(from: png)
                    if !ocr.isEmpty {
                        self.perform { try self.store?.updateOCRText(for: item.id, text: ocr) }
                    }
                }
            }
            toast("Hung page from Chrome")
        }
    }

    private func startTimers() {
        inboxTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.drainBrowserInbox() }
        }
        clockTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.now = Date() }
        }
    }

    private func syncFromStore() {
        guard let store else { return }
        items = store.items
        tags = store.tags
        schedule = store.schedule
    }

    private func perform(_ block: () throws -> Void) {
        do {
            try block()
            syncFromStore()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    func toast(_ message: String) {
        statusBanner = message
        bannerTimer?.invalidate()
        bannerTimer = Timer.scheduledTimer(withTimeInterval: 2.6, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.statusBanner = nil }
        }
    }
}
