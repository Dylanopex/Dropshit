import Carbon.HIToolbox
import Foundation

/// Registers system-wide keyboard shortcuts via Carbon `RegisterEventHotKey`.
/// Unlike `NSEvent` global key monitors, Carbon hotkeys do not require
/// Accessibility permission.
@MainActor
final class GlobalHotkeyManager {
    var onNewShelf: (() -> Void)?
    var onNewShelfFromClipboard: (() -> Void)?

    private static let signature: OSType = 0x44525348 // "DRSH"
    private static let newShelfID: UInt32 = 1
    private static let newShelfFromClipboardID: UInt32 = 2

    private var eventHandler: EventHandlerRef?
    private var hotKeyRefs: [EventHotKeyRef?] = []

    func start() {
        stop()

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, userData -> OSStatus in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr, hotKeyID.signature == GlobalHotkeyManager.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                let id = hotKeyID.id
                Task { @MainActor in
                    switch id {
                    case GlobalHotkeyManager.newShelfID:
                        manager.onNewShelf?()
                    case GlobalHotkeyManager.newShelfFromClipboardID:
                        manager.onNewShelfFromClipboard?()
                    default:
                        break
                    }
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandler
        )
        guard installStatus == noErr else { return }

        register(keyCode: UInt32(kVK_ANSI_N), modifiers: UInt32(optionKey | shiftKey), id: Self.newShelfID)
        register(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(optionKey | shiftKey), id: Self.newShelfFromClipboardID)
    }

    func stop() {
        for ref in hotKeyRefs {
            if let ref { UnregisterEventHotKey(ref) }
        }
        hotKeyRefs.removeAll()
        if let handler = eventHandler {
            RemoveEventHandler(handler)
            eventHandler = nil
        }
    }

    private func register(keyCode: UInt32, modifiers: UInt32, id: UInt32) {
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetEventDispatcherTarget(),
            0,
            &ref
        )
        if status == noErr {
            hotKeyRefs.append(ref)
        }
    }
}
