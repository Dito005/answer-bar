import AppKit

@MainActor
final class StatusItemController: NSObject {
    static let shared = StatusItemController()

    private var statusItem: NSStatusItem?
    private var noteField: NSTextField?
    private var noteDone: ((String?) -> Void)?
    private var isWorking = false
    private lazy var gray = dot(false)
    private lazy var white = dot(true)
    private var icon: NSImage { AppModel.shared.audioMode ? white : gray }

    private func dot(_ active: Bool) -> NSImage {
        NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            let path = NSBezierPath(ovalIn: NSRect(x: 3.5, y: 3.5, width: 9, height: 9))
            NSColor.black.withAlphaComponent(0.32).setStroke()
            path.stroke()
            NSColor(white: active ? 1 : 0.53, alpha: 1).setFill()
            path.fill()
            return true
        }
    }

    private func stopBlink() {
        isWorking = false
        statusItem?.button?.layer?.removeAnimation(forKey: "workingBlink")
    }

    private func blink(_ button: NSStatusBarButton) {
        button.image = icon
        isWorking = true
        guard let layer = button.layer,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              layer.animation(forKey: "workingBlink") == nil else { return }
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1.0
        pulse.toValue = 0.68
        pulse.duration = 0.65
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(pulse, forKey: "workingBlink")
    }

    @discardableResult private func fade(out: Bool) -> Bool {
        guard noteField == nil, let layer = statusItem?.button?.layer,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return false }
        let anim = CABasicAnimation(keyPath: "opacity")
        anim.fromValue = out ? 1 : 0
        anim.toValue = out ? 0 : 1
        anim.duration = 0.18
        anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        anim.isRemovedOnCompletion = !out
        anim.fillMode = .forwards
        layer.add(anim, forKey: "answerFade")
        return true
    }

    func fadeAnswerOut() -> Bool {
        guard case .group = AppModel.shared.display else { return false }
        return fade(out: true)
    }

    func install() {
        guard statusItem == nil else {
            apply()
            return
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "com.adeel.answerbar"
        if let button = item.button {
            button.wantsLayer = true
            button.image = icon
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(click)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        }
        statusItem = item
        apply()
    }

    func apply() {
        guard noteField == nil else { return }
        guard let item = statusItem, let button = item.button else { return }
        let display = AppModel.shared.display
        button.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let fading = button.layer?.animation(forKey: "answerFade") != nil
        button.layer?.removeAnimation(forKey: "answerFade")
        switch display {
        case .working, .audioProgress:
            button.imagePosition = .imageOnly
            button.title = ""
            item.length = NSStatusItem.squareLength
            button.toolTip = nil
            blink(button)
            return
        default: break
        }
        let wasBusy = isWorking
        stopBlink()
        button.image = icon
        switch display {
        case .working, .audioProgress: return
        case .idle:
            button.imagePosition = .imageOnly
            button.title = ""
            item.length = NSStatusItem.squareLength
            button.toolTip = (AppModel.shared.audioMode ? "Audio on · Tap Shift in Chrome" : "Audio off") + " · ⌃⌥⌘ toggle audio · ⌘⌥ screen · ⌘⌥A highlight + note · ⌃⌘A highlight · ⌘V copied picture. Right-click for settings."
            if fading { fade(out: false) }
        case .letter(let letter, let choice):
            showResult(letter, tip: choice, on: button, item: item)
        case .text(_, let copied):
            showResult(copied ? "✓" : "", tip: copied ? "Copied" : "Click to copy.", on: button, item: item)
        case .group(let title, _, let tip):
            showResult(title, tip: tip, on: button, item: item)
            if wasBusy { fade(out: false) }
        case .note(let title, let tip):
            showResult(title == "Copied" ? "✓" : "", tip: tip, on: button, item: item)
        }
    }

    private var recent: String?

    private func glyph(_ value: String) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let mark = NSAttributedString(string: value, attributes: [
                .font: NSFont.systemFont(ofSize: 15, weight: .bold), .foregroundColor: NSColor.black
            ])
            let size = mark.size()
            mark.draw(at: NSPoint(x: (rect.width-size.width)/2, y: (rect.height-size.height)/2))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = value
        return image
    }

    private func showResult(_ value: String, tip: String, on button: NSStatusBarButton, item: NSStatusItem) {
        let valid = ["A","B","C","D","E","F","✓"].contains(value)
        button.title = ""
        button.imagePosition = .imageOnly
        if valid {
            button.image = glyph(value)
        } else {
            button.image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
                NSColor.systemOrange.setFill()
                NSBezierPath(ovalIn: NSRect(x: 3, y: 3, width: 10, height: 10)).fill()
                return true
            }
        }
        if tip != "Copied" {
            recent = (valid ? value : "Status") + "\n" + tip.replacingOccurrences(of: "\nClick to copy.", with: "")
        }
        item.length = NSStatusItem.squareLength
        button.toolTip = tip
    }

    @objc private func click() {
        guard let event = NSApp.currentEvent, let button = statusItem?.button else { return }
        let rightClick = event.type == .rightMouseUp || event.modifierFlags.contains(.control)
        if rightClick {
            NSMenu.popUpContextMenu(makeMenu(), with: event, for: button)
        } else {
            AppModel.shared.copyCurrent()
        }
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let last = NSMenuItem(title: "Last Result or Error…", action: #selector(showRecent), keyEquivalent: "")
        last.target = self
        last.isEnabled = recent != nil
        menu.addItem(last)
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)

        let copy = NSMenuItem(title: "Copy Answer", action: #selector(copyAnswer), keyEquivalent: "")
        copy.target = self
        copy.isEnabled = AppModel.shared.copyableText != nil
        menu.addItem(copy)
        let details = NSMenuItem(title: "Last Listening Details…", action: #selector(showListeningResult), keyEquivalent: "")
        details.target = self
        details.isEnabled = AppModel.shared.lastListeningDetails != nil
        menu.addItem(details)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Answer Bar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    @objc private func showRecent() {
        guard let recent else { return }
        let alert = NSAlert()
        alert.messageText = "Last Result or Error"
        alert.informativeText = recent
        alert.addButton(withTitle: "Done")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func showListeningResult() {
        guard let details = AppModel.shared.lastListeningDetails else { return }
        let rows = details.components(separatedBy: "\n")
        let alert = NSAlert()
        alert.messageText = rows.first ?? "Listening details"
        alert.informativeText = rows.dropFirst().joined(separator: "\n")
        alert.addButton(withTitle: "Done")
        alert.addButton(withTitle: "Copy Details")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(details, forType: .string)
        }
    }

    @objc private func openSettings() {
        SettingsWindowController.shared.show()
    }

    @objc private func copyAnswer() {
        AppModel.shared.copyCurrent()
    }

    // MARK: Typed note, right in the menu bar

    private var noteText = ""
    private var noteHasHighlight = false
    private var noteTimeout: Task<Void, Never>?

    /// Turns the menu bar dot into a small text box. Keys go to the box while it's open
    /// (the app you're in keeps focus). Return sends, Esc cancels.
    func askForNote(hasHighlight: Bool, completion: @escaping (String?) -> Void) {
        finishNote(nil)
        stopBlink()
        statusItem?.button?.layer?.removeAnimation(forKey: "answerFade")
        guard let item = statusItem, let button = item.button else {
            completion(nil)
            return
        }
        noteDone = completion
        noteText = ""
        noteHasHighlight = hasHighlight

        let width: CGFloat = 280
        item.length = width
        button.title = ""
        button.image = nil
        button.toolTip = nil

        let height = button.bounds.height
        let field = NSTextField(labelWithString: "")
        field.frame = NSRect(x: 2, y: (height - 18) / 2, width: width - 4, height: 18)
        field.font = NSFont.systemFont(ofSize: 12)
        field.lineBreakMode = .byTruncatingHead
        field.drawsBackground = true
        field.backgroundColor = NSColor.white.withAlphaComponent(0.14)
        field.wantsLayer = true
        field.layer?.cornerRadius = 5
        button.addSubview(field)
        noteField = field
        renderNote()
        NoteCapture.isActive = true
        armNoteTimeout()
    }

    /// Called from the keyboard tap while the box is open.
    func noteKey(_ key: NoteKey) {
        guard noteField != nil else { return }
        switch key {
        case .text(let text):
            noteText += text
        case .delete:
            if !noteText.isEmpty { noteText.removeLast() }
        case .clearAll:
            noteText = ""
        case .submit:
            finishNote(noteText)
            return
        case .cancel:
            finishNote(nil)
            return
        }
        renderNote()
        armNoteTimeout()
    }

    private func renderNote() {
        guard let field = noteField else { return }
        if noteText.isEmpty {
            field.stringValue = noteHasHighlight ? " Type to add to the highlight · Return sends · Esc" : " Type a question · Return sends · Esc"
            field.textColor = .secondaryLabelColor
        } else {
            field.stringValue = " " + noteText + "▏"
            field.textColor = .labelColor
        }
    }

    private func armNoteTimeout() {
        noteTimeout?.cancel()
        noteTimeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000_000)
            guard !Task.isCancelled else { return }
            self?.finishNote(nil)
        }
    }

    private func finishNote(_ text: String?) {
        guard let field = noteField else { return }
        NoteCapture.isActive = false
        noteTimeout?.cancel()
        noteField = nil
        field.removeFromSuperview()
        let done = noteDone
        noteDone = nil
        apply()
        done?(text)
    }
}

enum NoteKey {
    case text(String)
    case delete
    case clearAll
    case submit
    case cancel
}

enum NoteCapture {
    nonisolated(unsafe) static var isActive = false
}
