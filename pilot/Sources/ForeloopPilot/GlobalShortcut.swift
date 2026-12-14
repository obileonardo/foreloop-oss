import Carbon.HIToolbox
import ForeloopCore

@MainActor
final class GlobalShortcut {
    private var eventHandler: EventHandlerRef?
    private var registration: EventHotKeyRef?
    private var action: (() -> Void)?

    func install(_ shortcut: TerminalShortcut, action: @escaping () -> Void) -> Bool {
        stop()
        self.action = action
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let owner = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, _, data in
            guard let data else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(data).takeUnretainedValue()
            Task { @MainActor in shortcut.action?() }
            return noErr
        }
        let target = GetApplicationEventTarget()
        guard InstallEventHandler(target, callback, 1, &event, owner, &eventHandler) == noErr else {
            stop()
            return false
        }
        var modifiers: UInt32 = 0
        for modifier in shortcut.modifiers {
            switch modifier {
            case .command: modifiers |= UInt32(cmdKey)
            case .control: modifiers |= UInt32(controlKey)
            case .option: modifiers |= UInt32(optionKey)
            case .shift: modifiers |= UInt32(shiftKey)
            }
        }
        let id = EventHotKeyID(signature: 0x464C5154, id: 1)
        guard RegisterEventHotKey(UInt32(shortcut.keyCode), modifiers, id, target, 0, &registration) == noErr else {
            stop()
            return false
        }
        return true
    }

    func stop() {
        if let registration { UnregisterEventHotKey(registration) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
        registration = nil
        eventHandler = nil
        action = nil
    }
}
