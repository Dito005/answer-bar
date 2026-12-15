import AppKit
import UniformTypeIdentifiers

@MainActor
final class SettingsWindowController: NSObject, NSTextFieldDelegate {
    static let shared = SettingsWindowController()

    private var panel: NSPanel?
    private var keyField: NSSecureTextField?
    private var accessButton: NSButton?
    private var fileList: NSStackView?

    func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        keyField?.stringValue = KeychainStore.load() ?? ""
        accessButton?.isHidden = SelectionReader.isTrusted()
        reloadFiles()
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
        panel.makeFirstResponder(keyField)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 520),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = "Answer Bar"
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true

        let title = NSTextField(labelWithString: "API key")
        title.font = .systemFont(ofSize: 13, weight: .semibold)

        let field = NSSecureTextField(frame: .zero)
        field.placeholderString = "OpenRouter API key"
        field.delegate = self
        field.font = .systemFont(ofSize: 13)
        keyField = field

        let help = NSTextField(wrappingLabelWithString: "OpenRouter key. Pictures and screenshots need it. Shift excludes course files. Other shortcuts may include them.\n\n⌃⌥⌘ toggles audio mode. White dot means on. Tap Shift in Chrome for audio or a screenshot if no player is found. ⌘⌥ screen. ⌘⌥A highlight + note. ⌃⌘A highlight. ⌘V picture. ⌃⌘V clipboard.")
        help.font = .systemFont(ofSize: 11)
        help.textColor = .secondaryLabelColor
        help.maximumNumberOfLines = 6

        let filesTitle = NSTextField(labelWithString: "Course files")
        filesTitle.font = .systemFont(ofSize: 13, weight: .semibold)

        let add = NSButton(title: "Add Files…", target: self, action: #selector(addFiles))
        add.bezelStyle = .rounded
        add.font = .systemFont(ofSize: 12)

        let list = NSStackView()
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 6
        list.translatesAutoresizingMaskIntoConstraints = false
        fileList = list

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .bezelBorder
        scroll.documentView = list

        let filesHelp = NSTextField(wrappingLabelWithString: "Text, Markdown, RTF, and PDF. Answer Bar uses these notes when a question matches them.")
        filesHelp.font = .systemFont(ofSize: 11)
        filesHelp.textColor = .secondaryLabelColor
        filesHelp.maximumNumberOfLines = 2

        let access = NSButton(title: "Allow Accessibility", target: self, action: #selector(openAccess))
        access.bezelStyle = .rounded
        access.font = .systemFont(ofSize: 12)
        accessButton = access

        let save = NSButton(title: "Save", target: self, action: #selector(save))
        save.bezelStyle = .rounded
        save.keyEquivalent = "\r"
        save.font = .systemFont(ofSize: 13, weight: .semibold)

        for view in [title, field, help, filesTitle, add, scroll, filesHelp, access, save] {
            view.translatesAutoresizingMaskIntoConstraints = false
            panel.contentView?.addSubview(view)
        }

        guard let content = panel.contentView else { return panel }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: 36),

            field.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            field.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            field.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 6),
            field.heightAnchor.constraint(equalToConstant: 24),

            help.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            help.trailingAnchor.constraint(equalTo: field.trailingAnchor),
            help.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 8),

            filesTitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            filesTitle.topAnchor.constraint(equalTo: help.bottomAnchor, constant: 16),

            add.trailingAnchor.constraint(equalTo: field.trailingAnchor),
            add.centerYAnchor.constraint(equalTo: filesTitle.centerYAnchor),

            scroll.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: field.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: filesTitle.bottomAnchor, constant: 8),
            scroll.heightAnchor.constraint(equalToConstant: 168),

            list.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor, constant: 8),
            list.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor, constant: -8),
            list.topAnchor.constraint(equalTo: scroll.contentView.topAnchor, constant: 8),
            list.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor, constant: -16),

            filesHelp.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            filesHelp.trailingAnchor.constraint(equalTo: field.trailingAnchor),
            filesHelp.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 8),

            access.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            access.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),

            save.trailingAnchor.constraint(equalTo: field.trailingAnchor),
            save.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
        ])
        return panel
    }

    private func reloadFiles() {
        guard let list = fileList else { return }
        for view in list.arrangedSubviews {
            list.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        let files = KnowledgeStore.files
        if files.isEmpty {
            let empty = NSTextField(labelWithString: "No course files yet.")
            empty.font = .systemFont(ofSize: 12)
            empty.textColor = .secondaryLabelColor
            list.addArrangedSubview(empty)
            return
        }
        for file in files {
            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 8
            let name = NSTextField(labelWithString: file.name)
            name.font = .systemFont(ofSize: 12)
            name.lineBreakMode = .byTruncatingMiddle
            name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let remove = NSButton(title: "Remove", target: self, action: #selector(removeFile(_:)))
            remove.identifier = NSUserInterfaceItemIdentifier(file.id)
            remove.bezelStyle = .inline
            remove.font = .systemFont(ofSize: 11)
            remove.setContentCompressionResistancePriority(.required, for: .horizontal)
            row.addArrangedSubview(name)
            row.addArrangedSubview(remove)
            list.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
        }
    }

    @objc private func addFiles() {
        let panel = NSOpenPanel()
        panel.title = "Add course files"
        panel.prompt = "Add"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = Self.fileTypes
        panel.begin { [weak self] response in
            guard response == .OK, let self else { return }
            Task { @MainActor in
                var problems: [String] = []
                for url in panel.urls {
                    do {
                        try KnowledgeStore.add(url)
                    } catch {
                        problems.append("\(url.lastPathComponent): \(error.localizedDescription)")
                    }
                }
                self.reloadFiles()
                if let message = problems.first {
                    self.alert(message)
                }
            }
        }
    }

    @objc private func removeFile(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        KnowledgeStore.remove(id: id)
        reloadFiles()
    }

    private func alert(_ message: String) {
        guard let panel else { return }
        let alert = NSAlert()
        alert.messageText = "Couldn't add that file"
        alert.informativeText = message
        alert.beginSheetModal(for: panel)
    }

    @objc private func save() {
        let value = keyField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if value.isEmpty {
            KeychainStore.delete()
        } else {
            KeychainStore.save(value)
        }
        panel?.close()
    }

    @objc private func openAccess() {
        SettingsOpener.openAccessibility()
    }

    private static let fileTypes: [UTType] = {
        var types: [UTType] = [.plainText, .utf8PlainText, .text, .pdf, .rtf, .html, .json]
        for ext in ["md", "markdown", "csv", "txt"] {
            if let type = UTType(filenameExtension: ext) {
                types.append(type)
            }
        }
        return types
    }()
}

enum SettingsOpener {
    static func openAccessibility() {
        let candidates = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
        ]
        for candidate in candidates {
            guard let url = URL(string: candidate) else { continue }
            if NSWorkspace.shared.open(url) { return }
        }
    }
}
