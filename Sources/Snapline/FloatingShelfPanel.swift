import AppKit
import SnaplineCore

/// Translucent floating overlay panel spanning the active display width.
/// Never steals keyboard focus and forwards clicks everywhere except cards and targets.
final class FloatingShelfPanel: NSPanel {
    var verticalPosition: Double = 0
    var panelHeight: CGFloat = 296
    var onScroll: ((NSEvent) -> Void)?

    init(contentView: NSView) {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isMovable = false
        becomesKeyOnlyIfNeeded = true
        ignoresMouseEvents = true
        self.contentView = contentView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, let onScroll {
            onScroll(event)
        } else {
            super.sendEvent(event)
        }
    }

    static func screenUnderCursor() -> NSScreen? {
        let cursor = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(cursor, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    func reposition(on screen: NSScreen? = nil) {
        guard let visible = (screen ?? Self.screenUnderCursor())?.visibleFrame else { return }
        let originY = ShelfGeometry.panelOriginY(
            visibleMinY: Double(visible.minY),
            visibleHeight: Double(visible.height),
            panelHeight: Double(panelHeight),
            verticalPosition: verticalPosition
        )
        let target = NSRect(x: visible.minX, y: CGFloat(originY), width: visible.width, height: panelHeight)
        if frame != target {
            setFrame(target, display: true)
        }
    }
}
