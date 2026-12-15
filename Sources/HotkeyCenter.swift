import AppKit
import Carbon
import CoreGraphics
import Foundation

@MainActor
final class HotkeyCenter {
    static let shared = HotkeyCenter()

    private var hotKeys: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private var pasteTap: CFMachPort?
    private var pasteSource: CFRunLoopSource?

    func start() {
        installHandlerIfNeeded()
        for hotKey in hotKeys {
            UnregisterEventHotKey(hotKey)
        }
        hotKeys.removeAll()

        let pairs: [(id: UInt32, key: UInt32, modifiers: UInt32)] = [
            (1, UInt32(kVK_ANSI_A), UInt32(controlKey | cmdKey)),
            (3, UInt32(kVK_ANSI_V), UInt32(controlKey | cmdKey)),
            (4, UInt32(kVK_ANSI_A), UInt32(cmdKey | optionKey)),
        ]
        var failed = false
        for pair in pairs {
            var hotKey: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: OSType(0x4142_4152), id: pair.id)
            let status = RegisterEventHotKey(
                pair.key,
                pair.modifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &hotKey
            )
            if status == noErr, let hotKey {
                hotKeys.append(hotKey)
            } else if pair.id == 1 {
                failed = true
            }
        }
        if failed {
            AppModel.shared.showShortcutProblem()
        }
        installPasteTap()
    }

    private func installHandlerIfNeeded() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ in
                var hotKeyID = EventHotKeyID()
                GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                let command = hotKeyID.id
                // ⌘⌥A uses ⌘⌥ too; don't also fire the screen answer when they're let go.
                ChordState.cancel()
                DispatchQueue.main.async {
                    switch command {
                    case 4:
                        AppModel.shared.answerWithNote()
                    case 2:
                        AppModel.shared.answerFromScreen()
                    case 3:
                        AppModel.shared.answerFromClipboard()
                    default:
                        AppModel.shared.answerFromSelection()
                    }
                }
                return noErr
            },
            1,
            &spec,
            nil,
            &handler
        )
    }

    private func installPasteTap() {
        guard pasteTap == nil else { return }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
            | CGEventMask(1 << CGEventType.keyUp.rawValue)
            | CGEventMask(1 << CGEventType.otherMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.leftMouseDragged.rawValue)
            | CGEventMask(1 << CGEventType.rightMouseDragged.rawValue)
            | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
            | CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.rightMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, _ in
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    ChordState.chord = ModifierChord()
                    if let tap = ChordState.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                    return Unmanaged.passUnretained(event)
                }
                if type == .flagsChanged {
                    ChordState.flagsChanged(event.flags, code: Int(event.getIntegerValueField(.keyboardEventKeycode)))
                    return Unmanaged.passUnretained(event)
                }
                if type == .keyDown, NoteCapture.isActive {
                    ChordState.cancel()
                    return NoteCapture.handle(event)
                }
                if type == .keyUp && !event.flags.contains(.maskShift) { return Unmanaged.passUnretained(event) }
                // A modified keystroke or pointer gesture cancels a pending tap.
                ChordState.cancel()
                guard type == .keyDown else { return Unmanaged.passUnretained(event) }

                let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
                let flags = event.flags
                let commandOnly = flags.contains(.maskCommand)
                    && !flags.contains(.maskControl)
                    && !flags.contains(.maskShift)
                    && !flags.contains(.maskAlternate)
                let repeatCount = event.getIntegerValueField(.keyboardEventAutorepeat)
                guard commandOnly, keyCode == Int64(kVK_ANSI_V), repeatCount == 0 else {
                    return Unmanaged.passUnretained(event)
                }
                guard ClipboardImages.containsImage else {
                    return Unmanaged.passUnretained(event)
                }
                DispatchQueue.main.async {
                    guard NSApp.keyWindow == nil else { return }
                    AppModel.shared.answerFromClipboard()
                }
                return nil
            },
            userInfo: nil
        ) else { return }

        pasteTap = tap
        ChordState.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        pasteSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }
}

/// ⌘⌥ on its own: press Command and Option together, let go without touching another key.
enum ChordState {
    nonisolated(unsafe) static var tap: CFMachPort?
    nonisolated(unsafe) static var chord = ModifierChord()
    static func cancel() { chord.cancel() }
    static func flagsChanged(_ flags: CGEventFlags, code: Int) {
        let action = chord.update(flags, shiftEvent: code == kVK_Shift || code == kVK_RightShift)
        guard action != .none, !NoteCapture.isActive else { return }
        DispatchQueue.main.async {
            switch action {
            case .toggle: AppModel.shared.toggleAudioMode()
            case .shift: AppModel.shared.requestFromShift()
            case .screen: AppModel.shared.answerFromScreen()
            case .none: break
            }
        }
    }
}

struct ModifierChord {
    enum Action { case none, screen, toggle, shift }
    private var pending = Action.none
    private var start = 0.0
    private var held = false
    private var blocked = false

    mutating func cancel() {
        pending = .none
        blocked = held
    }

    mutating func update(_ flags: CGEventFlags, shiftEvent: Bool = false, now: Double = ProcessInfo.processInfo.systemUptime) -> Action {
        let pair: CGEventFlags = [.maskCommand, .maskAlternate]
        let triple = pair.union(.maskControl)
        let keys = flags.intersection(triple)
        let shifting = flags.contains(.maskShift)
        held = !keys.isEmpty || shifting
        defer { if !held { blocked = false } }
        if flags.contains(.maskSecondaryFn) || (shifting && !keys.isEmpty) {
            cancel()
            return .none
        }
        if blocked { return .none }
        if pending == .shift {
            cancel()
            return shiftEvent && !held && now - start < 0.45 ? .shift : .none
        }
        if shifting {
            if shiftEvent { pending = .shift; start = now }
            else { cancel() }
            return .none
        }
        if shiftEvent { cancel(); return .none }
        if keys == triple {
            pending = .toggle
            return .none
        }
        if pending == .toggle { cancel(); return .toggle }
        if keys == pair {
            if pending != .screen { pending = .screen; start = now }
        } else if pending == .screen {
            cancel()
            if now - start < 1.2 { return .screen }
        }
        return .none
    }
}

extension NoteCapture {
    /// While the menu bar box is open, typing goes into it instead of the front app.
    static func handle(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        let command = flags.contains(.maskCommand)
        let key: NoteKey?
        switch keyCode {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            key = .submit
        case kVK_Escape:
            key = .cancel
        case kVK_Delete, kVK_ForwardDelete:
            key = command ? .clearAll : .delete
        default:
            if command {
                if keyCode == kVK_ANSI_V {
                    let pasted = NSPasteboard.general.string(forType: .string) ?? ""
                    key = pasted.isEmpty ? nil : .text(pasted.replacingOccurrences(of: "\n", with: " "))
                } else {
                    return Unmanaged.passUnretained(event)  // let other ⌘ shortcuts through
                }
            } else {
                var length = 0
                var chars = [UniChar](repeating: 0, count: 8)
                event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &length, unicodeString: &chars)
                let text = String(utf16CodeUnits: chars, count: length)
                    .filter { !$0.isNewline && $0 != "\t" && !($0.unicodeScalars.first.map { $0.value < 32 || $0.value == 127 } ?? true) }
                key = text.isEmpty ? nil : .text(text)
            }
        }
        if let key {
            DispatchQueue.main.async {
                StatusItemController.shared.noteKey(key)
            }
        }
        return nil
    }
}
