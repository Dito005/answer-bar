import AppKit
import ApplicationServices

enum CaptureError: Error {
    case needsAccessibility
    case nothingHighlighted
}

@MainActor
enum SelectionReader {
    static func capture() async -> Result<String, CaptureError> {
        guard promptForAccessibilityIfNeeded() else {
            return .failure(.needsAccessibility)
        }

        if let selected = selectedTextViaAccessibility() {
            return .success(selected)
        }

        if let copied = await selectedTextViaCopy() {
            return .success(copied)
        }

        return .failure(.nothingHighlighted)
    }

    static func isTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    static func promptForTrust() -> Bool {
        promptForAccessibilityIfNeeded()
    }

    private static func promptForAccessibilityIfNeeded() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    private static func selectedTextViaAccessibility() -> String? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.25)

        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused
        else { return nil }

        let element = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.25)

        var selected: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selected) == .success,
              let text = selected as? String
        else { return nil }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private static func selectedTextViaCopy() async -> String? {
        let pasteboard = NSPasteboard.general
        let backup = PasteboardBackup.capture(from: pasteboard)
        defer { backup.restore(to: pasteboard) }

        let token = "answer-bar-\(UUID().uuidString)"
        pasteboard.clearContents()
        pasteboard.setString(token, forType: .string)

        postCommandC()

        for _ in 0..<20 {
            try? await Task.sleep(nanoseconds: 20_000_000)
            if let text = pasteboard.string(forType: .string), text != token {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
        }
        return nil
    }

    private static func postCommandC() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: false)
        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand

        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid() {
            keyDown?.postToPid(pid)
            keyUp?.postToPid(pid)
        } else {
            keyDown?.post(tap: .cghidEventTap)
            keyUp?.post(tap: .cghidEventTap)
        }
    }
}

private struct PasteboardBackup {
    struct Item {
        var contents: [NSPasteboard.PasteboardType: Data]
    }

    var items: [Item]

    static func capture(from pasteboard: NSPasteboard) -> PasteboardBackup {
        let items = (pasteboard.pasteboardItems ?? []).map { item in
            var contents: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    contents[type] = data
                }
            }
            return Item(contents: contents)
        }
        return PasteboardBackup(items: items)
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        let objects: [NSPasteboardItem] = items.compactMap { item in
            guard !item.contents.isEmpty else { return nil }
            let copy = NSPasteboardItem()
            for (type, data) in item.contents {
                copy.setData(data, forType: type)
            }
            return copy
        }
        if !objects.isEmpty {
            pasteboard.writeObjects(objects)
        }
    }
}
