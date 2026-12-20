import AppKit
import Carbon

/// Compact, conflict-safe Carbon global hotkey registration.
final class GlobalShortcut {
    struct Combo: Codable, Equatable {
        let keyCode: UInt32
        let carbonModifiers: UInt32

        static let toggleShelf = Combo(keyCode: UInt32(kVK_ANSI_L), carbonModifiers: UInt32(controlKey | optionKey))
        static let searchShelf = Combo(keyCode: UInt32(kVK_ANSI_F), carbonModifiers: UInt32(controlKey | optionKey))
        static let quickIdea = Combo(keyCode: UInt32(kVK_ANSI_N), carbonModifiers: UInt32(controlKey | optionKey))

        var displayString: String {
            var parts = ""
            if carbonModifiers & UInt32(controlKey) != 0 { parts += "⌃" }
            if carbonModifiers & UInt32(optionKey) != 0 { parts += "⌥" }
            if carbonModifiers & UInt32(shiftKey) != 0 { parts += "⇧" }
            if carbonModifiers & UInt32(cmdKey) != 0 { parts += "⌘" }
            parts += Self.keyLabel(for: keyCode)
            return parts
        }

        private static func keyLabel(for code: UInt32) -> String {
            switch Int(code) {
            case kVK_ANSI_L: return "L"
            case kVK_ANSI_F: return "F"
            case kVK_ANSI_N: return "N"
            case kVK_ANSI_T: return "T"
            case kVK_ANSI_S: return "S"
            case kVK_Space: return "Space"
            default: return "Key\(code)"
            }
        }
    }

    private static var nextID: UInt32 = 1
    private static var registry: [UInt32: () -> Void] = [:]
    private static var handlerRef: EventHandlerRef?

    private let id: UInt32
    private var hotKeyRef: EventHotKeyRef?

    init?(combo: Combo, action: @escaping () -> Void) {
        Self.installDispatcherIfNeeded()
        id = Self.nextID
        Self.nextID &+= 1
        Self.registry[id] = action

        var ref: EventHotKeyRef?
        let signature = OSType(0x534E_504C) // 'SNPL'
        let hotKeyID = EventHotKeyID(signature: signature, id: id)
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.carbonModifiers,
            hotKeyID,
            GetEventDispatcherTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else {
            Self.registry.removeValue(forKey: id)
            return nil
        }
        hotKeyRef = ref
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        Self.registry.removeValue(forKey: id)
    }

    private static func installDispatcherIfNeeded() {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, _ in
                guard let event else { return noErr }
                var pressedID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &pressedID
                )
                guard err == noErr else { return err }
                let callback = GlobalShortcut.registry[pressedID.id]
                DispatchQueue.main.async { callback?() }
                return noErr
            },
            1,
            &spec,
            nil,
            &handlerRef
        )
    }
}
