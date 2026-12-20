import AppKit
import SnaplineCore
import SwiftUI
import UserNotifications

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    let model = SnaplineAppModel()

    private var shelfPanel: FloatingShelfPanel!
    private var statusItem: NSStatusItem!
    private var workspaceWindow: NSWindow?
    private var clipboardMonitor: ClipboardMonitor!
    private var screenshotMonitor: FolderMonitor?
    private var mouseTimer: Timer?
    private var toggleHotKey: GlobalShortcut?
    private var searchHotKey: GlobalShortcut?
    private var quickIdeaHotKey: GlobalShortcut?

    private var wasMouseDown = false
    private var dragSnapshot: (snapshot: WindowDragSnapshot, startedAt: Date, startPoint: NSPoint, maxDist: Double, enteredAt: Date?)?
    private var awaySince: Date?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let hosting = NSHostingView(rootView: ShelfOverlayView(model: model))
        hosting.sizingOptions = []
        shelfPanel = FloatingShelfPanel(contentView: hosting)
        shelfPanel.verticalPosition = model.verticalPosition
        shelfPanel.reposition()
        shelfPanel.orderFrontRegardless()

        model.onLayoutChange = { [weak self] in
            guard let self else { return }
            self.shelfPanel.verticalPosition = self.model.verticalPosition
            self.shelfPanel.reposition()
            if self.model.alwaysVisible {
                self.model.shelfVisible = true
            }
        }
        model.onRevealShelf = { [weak self] in self?.showShelf() }
        model.onOpenWorkspace = { [weak self] tab in self?.openWorkspace(tab: tab) }

        if NotificationService.isSupported {
            UNUserNotificationCenter.current().delegate = self
        }

        setupMenuBar()
        setupMonitors()
        setupHotKeys()

        if model.alwaysVisible {
            model.shelfVisible = true
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openWorkspace(tab: nil)
        return true
    }

    // MARK: Menu Bar

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "paperclip", accessibilityDescription: "Snapline")
            button.image?.isTemplate = true
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(actionItem(model.shelfVisible ? "Hide Shelf" : "Show Shelf", key: "l") { [weak self] in
            self?.toggleShelf()
        })
        menu.addItem(actionItem("Open Workspace…") { [weak self] in self?.openWorkspace(tab: .shelf) })
        menu.addItem(actionItem("Done Spike 3D…") { [weak self] in self?.openWorkspace(tab: .spike) })
        menu.addItem(.separator())
        menu.addItem(actionItem("New Item / Reminder…") { [weak self] in
            self?.openWorkspace(tab: .shelf)
            self?.model.showAddSheet = true
        })
        menu.addItem(actionItem("Capture App Window…") { [weak self] in
            self?.openWorkspace(tab: .shelf)
            self?.model.showWindowPicker = true
        })
        menu.addItem(actionItem("Connect Chrome…") { [weak self] in
            self?.openWorkspace(tab: .shelf)
            self?.model.showChromeGuide = true
        })
        menu.addItem(.separator())
        let always = actionItem("Always Show Shelf") { [weak self] in
            self?.model.alwaysVisible.toggle()
        }
        always.state = model.alwaysVisible ? .on : .off
        menu.addItem(always)
        let clip = actionItem("Watch Clipboard") { [weak self] in
            self?.clipboardMonitor.isEnabled.toggle()
        }
        clip.state = clipboardMonitor.isEnabled ? .on : .off
        menu.addItem(clip)
        menu.addItem(actionItem("Settings…") { [weak self] in
            self?.openWorkspace(tab: .shelf)
            self?.model.showSettingsSheet = true
        })
        menu.addItem(.separator())
        menu.addItem(actionItem("Quit Snapline", key: "q") { NSApp.terminate(nil) })
    }

    private func actionItem(_ title: String, key: String = "", handler: @escaping () -> Void) -> NSMenuItem {
        let item = ActionMenuItem(title: title, keyEquivalent: key, handler: handler)
        return item
    }

    // MARK: Hotkeys & Monitors

    private func setupHotKeys() {
        toggleHotKey = GlobalShortcut(combo: .toggleShelf) { [weak self] in self?.toggleShelf() }
        searchHotKey = GlobalShortcut(combo: .searchShelf) { [weak self] in self?.openWorkspace(tab: .shelf) }
        quickIdeaHotKey = GlobalShortcut(combo: .quickIdea) { [weak self] in
            self?.openWorkspace(tab: .shelf)
            self?.model.showAddSheet = true
        }
    }

    private func setupMonitors() {
        clipboardMonitor = ClipboardMonitor { [weak self] event in
            guard let self else { return }
            switch event {
            case .image(let png):
                self.model.importImageData(png, title: "Clipboard Image")
            case .text(let text):
                let firstLine = String(text.components(separatedBy: .newlines).first ?? text).prefix(80)
                let looksCode = text.contains("{") || text.contains("func ") || text.contains("const ")
                self.model.addNoteOrIdea(title: String(firstLine), body: text, kind: looksCode ? .code : .note)
            case .url(let url):
                self.model.addNoteOrIdea(title: url.host ?? url.absoluteString, kind: .webPage, urlString: url.absoluteString)
            case .secret(let secret):
                self.model.addSecret(secret)
            }
        }
        clipboardMonitor.start()

        let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
        screenshotMonitor = FolderMonitor(folder: desktop) { [weak self] url in
            let name = url.lastPathComponent.lowercased()
            if name.contains("screenshot") || name.contains("captura") || name.contains("screen recording") {
                self?.model.importFile(url, kindOverride: .screenshot)
            }
        }
        screenshotMonitor?.start()

        mouseTimer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickMouse() }
        }
    }

    private func tickMouse() {
        let mouse = NSEvent.mouseLocation
        let now = Date()
        let isDown = (NSEvent.pressedMouseButtons & 1) != 0
        defer { wasMouseDown = isDown }

        // Top-edge hover reveal when shelf is hidden.
        if !model.shelfVisible && !model.alwaysVisible {
            if let screen = FloatingShelfPanel.screenUnderCursor(),
               mouse.y >= screen.frame.maxY - 3,
               abs(mouse.x - screen.frame.midX) < 180 {
                showShelf()
            }
            return
        }

        // Hit-test pass-through: clicks pass through empty areas to apps underneath.
        let local = shelfPanel.convertPoint(fromScreen: mouse)
        let flipped = CGPoint(x: local.x, y: shelfPanel.frame.height - local.y)
        let overCard = model.cardHitRects.values.contains { $0.insetBy(dx: -4, dy: -4).contains(flipped) }
        let overDrop = model.externalDragActive && model.dropTargetRect.insetBy(dx: -16, dy: -12).contains(flipped)
        let acceptEvents = overCard || overDrop || model.draggingItemID != nil
        if shelfPanel.ignoresMouseEvents == acceptEvents {
            shelfPanel.ignoresMouseEvents = !acceptEvents
        }

        // Detect external file/URL/window drags onto the shelf.
        let dragPB = NSPasteboard(name: .drag)
        let hasPasteboardDrag = isDown && model.draggingItemID == nil
            && (dragPB.types ?? []).contains { [.fileURL, .tiff, .png, .URL, .string].contains($0) }

        if isDown && !wasMouseDown && model.draggingItemID == nil {
            if let app = NSWorkspace.shared.frontmostApplication,
               app.bundleIdentifier != Bundle.main.bundleIdentifier,
               let snap = WindowRestoreService.snapshotTitleBar(at: mouse, process: app) {
                dragSnapshot = (snap, now, mouse, 0, nil)
            }
        }

        if isDown, var drag = dragSnapshot {
            drag.maxDist = max(drag.maxDist, hypot(mouse.x - drag.startPoint.x, mouse.y - drag.startPoint.y))
            let insideDrop = model.dropTargetRect.insetBy(dx: -16, dy: -12).contains(flipped)
            if insideDrop {
                if drag.enteredAt == nil { drag.enteredAt = now }
            } else {
                drag.enteredAt = nil
            }
            dragSnapshot = drag
            model.externalDragActive = hasPasteboardDrag || drag.maxDist >= 18
            model.externalDragHighlighted = insideDrop && model.externalDragActive
        } else if !isDown {
            if let drag = dragSnapshot {
                dragSnapshot = nil
                let dwell = drag.enteredAt.map { now.timeIntervalSince($0) } ?? 0
                let insideDrop = model.dropTargetRect.insetBy(dx: -16, dy: -12).contains(flipped)
                if WindowDragDetector.isDeliberateDrop(
                    travelDistance: drag.maxDist,
                    duration: now.timeIntervalSince(drag.startedAt),
                    dwellInTarget: dwell,
                    insideTarget: insideDrop
                ) {
                    Task { await self.captureAndRestore(drag.snapshot) }
                }
            }
            model.externalDragActive = false
            model.externalDragHighlighted = false
        } else {
            model.externalDragActive = hasPasteboardDrag
            model.externalDragHighlighted = false
        }

        // Auto-hide when cursor leaves (unless always visible or dragging).
        if model.alwaysVisible || model.externalDragActive || model.draggingItemID != nil {
            awaySince = nil
            return
        }
        let inShelf = NSMouseInRect(mouse, shelfPanel.frame.insetBy(dx: -10, dy: -20), false)
        if inShelf {
            awaySince = nil
        } else {
            let start = awaySince ?? now
            awaySince = start
            if now.timeIntervalSince(start) > 0.55 {
                model.shelfVisible = false
                awaySince = nil
            }
        }
    }

    private func captureAndRestore(_ snapshot: WindowDragSnapshot) async {
        do {
            let captured = try await WindowSnapService.capture(bundleID: snapshot.bundleID, preferredWindowID: snapshot.windowID)
            model.importWindow(captured)
            restoreLoop(snapshot, prompt: true, attempts: 60)
        } catch {
            model.errorBanner = error.localizedDescription
        }
    }

    private func restoreLoop(_ snapshot: WindowDragSnapshot, prompt: Bool, attempts: Int) {
        if WindowRestoreService.restore(snapshot, promptForAX: prompt) || attempts <= 0 { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.restoreLoop(snapshot, prompt: false, attempts: attempts - 1)
        }
    }

    private func showShelf() {
        shelfPanel.reposition()
        shelfPanel.orderFrontRegardless()
        model.shelfVisible = true
        awaySince = nil
    }

    private func toggleShelf() {
        if model.shelfVisible {
            model.shelfVisible = false
        } else {
            showShelf()
        }
    }

    // MARK: Workspace Window & Dock Lifecycle

    private func openWorkspace(tab: WorkspaceTab?) {
        if let tab { model.selectedTab = tab }
        NSApp.setActivationPolicy(.regular)
        if let window = workspaceWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1040, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Snapline"
        window.minSize = NSSize(width: 780, height: 520)
        window.contentView = NSHostingView(rootView: WorkspaceWindowView(model: model))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        workspaceWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === workspaceWindow {
            DispatchQueue.main.async { [weak self] in
                if self?.workspaceWindow?.isVisible != true {
                    NSApp.setActivationPolicy(.accessory)
                }
            }
        }
    }

    // MARK: Notifications

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier
        await MainActor.run { [weak self] in
            guard let self,
                  let itemID = NotificationService.itemID(from: id),
                  let item = self.model.items.first(where: { $0.id == itemID }) else { return }
            self.model.open(item)
        }
    }
}

extension AppController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu(menu)
    }
}

private final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, keyEquivalent: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(trigger), keyEquivalent: keyEquivalent)
        self.target = self
    }

    required init(coder: NSCoder) { fatalError("Not implemented") }

    @objc private func trigger() { handler() }
}
