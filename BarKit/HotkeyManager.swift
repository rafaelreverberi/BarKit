import AppKit
import Carbon
import Observation

@MainActor @Observable
final class HotkeyManager {
    private(set) var failures: [ShortcutAction: String] = [:]
    @ObservationIgnored private var keys: [EventHotKeyRef] = []
    @ObservationIgnored private var handler: EventHandlerRef?
    @ObservationIgnored private(set) var isRecording = false
    var action: ((ShortcutAction) -> Void)?
    private static let signature: OSType = 0x42724B74

    func register(_ shortcuts: [ShortcutAction: Shortcut]) {
        for key in keys { UnregisterEventHotKey(key) }
        keys.removeAll()
        failures.removeAll()
        if handler == nil {
            var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard status == noErr else { return status }
                return MainActor.assumeIsolated {
                    Unmanaged<HotkeyManager>.fromOpaque(context).takeUnretainedValue().handle(id)
                }
            }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        let reserved = Self.systemShortcuts()
        for (index, action) in ShortcutAction.registered.enumerated() {
            let shortcut = action.binding(in: shortcuts)
            if shortcut.conflicts(with: ShortcutAction.quit.standard) {
                failures[action] = tr("BarKit already uses this shortcut.", "BarKit verwendet diese Kombination bereits.")
            } else if reserved.contains(where: { $0.conflicts(with: shortcut) }) {
                failures[action] = tr("macOS already uses this shortcut.", "Diese Kombination ist in macOS bereits belegt.")
            } else {
                var key: EventHotKeyRef?
                let id = EventHotKeyID(signature: Self.signature, id: UInt32(index))
                let status = RegisterEventHotKey(shortcut.key, shortcut.modifiers, id, GetApplicationEventTarget(),
                                                 OptionBits(kEventHotKeyExclusive), &key)
                if status == noErr, let key, handler != nil {
                    keys.append(key)
                } else {
                    if let key { UnregisterEventHotKey(key) }
                    failures[action] = status == eventHotKeyExistsErr ? tr("Another app already uses this shortcut.", "Eine andere App verwendet diese Kombination.") :
                        tr("Could not register the shortcut (\(status)).", "Registrierung fehlgeschlagen (\(status)).")
                }
            }
        }
    }

    private func handle(_ id: EventHotKeyID) -> OSStatus {
        guard id.signature == Self.signature, ShortcutAction.registered.indices.contains(Int(id.id)) else {
            return OSStatus(eventNotHandledErr)
        }
        if !isRecording { action?(ShortcutAction.registered[Int(id.id)]) }
        return noErr
    }

    func beginRecording() {
        for key in keys { UnregisterEventHotKey(key) }
        keys.removeAll()
        isRecording = true
    }

    func endRecording(_ shortcuts: [ShortcutAction: Shortcut]) {
        isRecording = false
        register(shortcuts)
    }

    static func systemShortcuts() -> [Shortcut] {
        var raw: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&raw) == noErr, let raw else { return [] }
        let entries = raw.takeRetainedValue() as? [[String: NSNumber]] ?? []
        return entries.compactMap { item in
            guard item[kHISymbolicHotKeyEnabled as String]?.boolValue == true,
                  let code = item[kHISymbolicHotKeyCode as String]?.uint32Value,
                  let modifiers = item[kHISymbolicHotKeyModifiers as String]?.uint32Value else { return nil }
            return Shortcut(key: code, modifiers: modifiers & 0x1b00, label: "")
        }
    }

    static func shortcut(for event: NSEvent) -> Shortcut? {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !modifiers.intersection([.option, .control, .command]).isEmpty, !modifiers.contains(.function) || event.specialKey != nil else { return nil }
        let carbon = (modifiers.contains(.option) ? UInt32(optionKey) : 0) |
            (modifiers.contains(.control) ? UInt32(controlKey) : 0) |
            (modifiers.contains(.command) ? UInt32(cmdKey) : 0) |
            (modifiers.contains(.shift) ? UInt32(shiftKey) : 0)
        let label: String
        switch event.keyCode {
        case 49: label = "Space"
        case 36: label = "↩"
        case 48: label = "⇥"
        case 51: label = "⌫"
        case 123: label = "←"
        case 124: label = "→"
        case 125: label = "↓"
        case 126: label = "↑"
        default:
            if let key = event.charactersIgnoringModifiers, !key.isEmpty,
               key.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .privateUse }) {
                label = key.uppercased()
            } else {
                label = "Key \(event.keyCode)"
            }
        }
        return Shortcut(key: UInt32(event.keyCode), modifiers: carbon, label: label)
    }
}
