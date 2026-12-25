import Carbon.HIToolbox
import Foundation

final class GlobalHotKeyManager {
    enum HotKeyAction: UInt32 {
        case toggleDrawing = 1
        case toggleGhost = 2
        case toggleSpotlight = 3
        case cycleBoard = 4
        case clearAll = 5
    }

    private static let signature: OSType = 0x4D42_5253 // "MBRS"

    private var hotKeyRefs: [EventHotKeyRef] = []
    private var eventHandlerRef: EventHandlerRef?
    private var callbacks: [UInt32: () -> Void] = [:]

    init() {
        installEventHandler()
    }

    deinit {
        unregisterAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    func registerDefaults(
        onToggleDrawing: @escaping () -> Void,
        onToggleGhost: @escaping () -> Void,
        onToggleSpotlight: @escaping () -> Void,
        onCycleBoard: @escaping () -> Void,
        onClearAll: @escaping () -> Void
    ) {
        unregisterAll()

        let mods = UInt32(controlKey | optionKey)
        register(action: .toggleDrawing, keyCode: UInt32(kVK_ANSI_A), modifiers: mods, callback: onToggleDrawing)
        register(action: .toggleGhost, keyCode: UInt32(kVK_ANSI_G), modifiers: mods, callback: onToggleGhost)
        register(action: .toggleSpotlight, keyCode: UInt32(kVK_ANSI_L), modifiers: mods, callback: onToggleSpotlight)
        register(action: .cycleBoard, keyCode: UInt32(kVK_ANSI_W), modifiers: mods, callback: onCycleBoard)
        register(action: .clearAll, keyCode: UInt32(kVK_ANSI_X), modifiers: mods, callback: onClearAll)
    }

    func unregisterAll() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        callbacks.removeAll()
    }

    private func register(
        action: HotKeyAction,
        keyCode: UInt32,
        modifiers: UInt32,
        callback: @escaping () -> Void
    ) {
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: action.rawValue)
        var hotKeyRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if status == noErr, let ref = hotKeyRef {
            hotKeyRefs.append(ref)
            callbacks[action.rawValue] = callback
        }
    }

    private func installEventHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        var handlerRef: EventHandlerRef?

        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { (_, event, userData) -> OSStatus in
                guard let event, let userData else {
                    return OSStatus(eventNotHandledErr)
                }
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard err == noErr, hotKeyID.signature == GlobalHotKeyManager.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                manager.handleHotKey(id: hotKeyID.id)
                return noErr
            },
            1,
            &eventSpec,
            selfPointer,
            &handlerRef
        )

        if status == noErr {
            eventHandlerRef = handlerRef
        }
    }

    private func handleHotKey(id: UInt32) {
        guard let action = callbacks[id] else { return }
        DispatchQueue.main.async {
            action()
        }
    }
}
