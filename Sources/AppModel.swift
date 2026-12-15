import AppKit
import Foundation

enum BarDisplay: Equatable {
    case idle
    case working
    case audioProgress(String)
    case letter(String, choice: String)
    case text(String, copied: Bool)
    case group(title: String, copy: String, tip: String)
    case note(String, tip: String)
}

@MainActor
final class AppModel {
    static let shared = AppModel()

    private(set) var display: BarDisplay = .idle
    private(set) var lastListeningDetails: String?
    private(set) var audioMode = false
    private var audioID: Int?
    private var steady: BarDisplay = .idle
    private var solveID = 0
    private var isCapturing = false
    private var worker: Task<Void, Never>?
    private var restoreTask: Task<Void, Never>?
    private var dismissTask: Task<Void, Never>?
    private var answerGeneration = 0
    private var promptedForAccess = false

    var copyableText: String? {
        switch steady {
        case .letter(let letter, _):
            letter
        case .text(let answer, _):
            answer
        case .group(_, let copy, _):
            copy
        default:
            nil
        }
    }

    func prepare() {
        if SelectionReader.isTrusted() {
            publish()
        } else {
            refreshAccess()
        }
        Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 700_000_000)
                refreshAccess()
            }
        }
    }

    private func refreshAccess() {
        if SelectionReader.isTrusted() {
            if case .note("Access", _) = display {
                display = steady
                publish()
            }
            return
        }
        guard case .idle = display else { return }
        if !promptedForAccess {
            promptedForAccess = true
            _ = SelectionReader.promptForTrust()
            if SelectionReader.isTrusted() { return }
        }
        showNote(
            "Access",
            tip: "Turn on Answer Bar in System Settings → Privacy & Security → Accessibility. The menu bar clears as soon as macOS allows it.",
            sticky: true
        )
    }

    func answerFromSelection() {
        if isCapturing { return }
        invalidateAnswerTimer()
        solveID += 1
        let id = solveID
        isCapturing = true
        display = .working
        publish()

        Task {
            let result = await SelectionReader.capture()
            isCapturing = false
            guard id == solveID else { return }
            switch result {
            case .success(let text):
                enqueue(text, id: id)
            case .failure(.needsAccessibility):
                showNote(
                    "Access",
                    tip: "Turn on Answer Bar in System Settings → Privacy & Security → Accessibility.",
                    sticky: true
                )
            case .failure(.nothingHighlighted):
                showNote("Select", tip: "Highlight a question, then press ⌃⌘A.", sticky: false)
            }
        }
    }

    /// ⌘⌥A: grab the highlight, then type a note in the menu bar and send both.
    func answerWithNote() {
        if isCapturing { return }
        invalidateAnswerTimer()
        isCapturing = true
        Task {
            let result = await SelectionReader.capture()
            isCapturing = false
            var highlight = ""
            switch result {
            case .success(let text):
                highlight = text
            case .failure(.needsAccessibility):
                showNote("Access", tip: "Turn on Answer Bar in System Settings → Privacy & Security → Accessibility.", sticky: true)
                return
            case .failure(.nothingHighlighted):
                break
            }
            StatusItemController.shared.askForNote(hasHighlight: !highlight.isEmpty) { [weak self] typed in
                guard let self, let typed else { return }
                let note = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !highlight.isEmpty || !note.isEmpty else { return }
                self.solveID += 1
                let id = self.solveID
                self.display = .working
                self.publish()
                self.enqueue(highlight.isEmpty ? note : highlight, note: highlight.isEmpty ? "" : note, id: id)
            }
        }
    }

    func answerFromClipboard() {
        if let image = ClipboardImages.jpeg() {
            solveImage(image)
            return
        }
        let text = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else {
            showNote("Empty", tip: "Copy a picture or text first. ⌘V sends a picture. ⌃⌘V sends whatever is copied.", sticky: false)
            return
        }
        invalidateAnswerTimer()
        solveID += 1
        let id = solveID
        display = .working
        publish()
        enqueue(text, id: id)
    }

    func toggleAudioMode() {
        audioMode.toggle()
        if audioID == solveID {
            solveID += 1
            worker?.cancel()
            audioID = nil
            invalidateAnswerTimer()
            restoreTask?.cancel()
            steady = .idle
            display = .idle
        }
        publish()
    }

    func requestFromShift() {
        guard audioMode, !NoteCapture.isActive, !isCapturing,
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.google.Chrome" else { return }
        // Don't bill twice for the same in-flight request.
        switch display {
        case .working, .audioProgress: return
        default: break
        }
        answerFromChrome()
    }

    private func answerFromChrome() {
        guard !isCapturing else { return }
        invalidateAnswerTimer()
        restoreTask?.cancel()
        worker?.cancel()
        solveID += 1
        let id = solveID
        steady = .idle
        audioID = id
        display = .audioProgress("Checking the current Chrome tab…")
        publish()
        worker = Task {
            do {
                let page = try await TabAudio.read { [weak self] title, detail in
                    guard let self, self.solveID == id else { return }
                    if title.hasPrefix("Listening") {
                        self.display = .audioProgress(detail)
                    } else {
                        let hint = title == "Play + click" ? "Reload Answer Bar Audio in Chrome." : title + ". " + detail
                        self.display = .note("!", tip: hint)
                    }
                    self.publish()
                }
                guard id == solveID else { return }
                if page.needsScreen {
                    guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.google.Chrome" else {
                        throw AnswerError.failed("Return to Chrome and tap Shift again.")
                    }
                    display = .working
                    publish()
                    let image = try await ScreenGrabber.jpeg()
                    guard id == solveID, !Task.isCancelled,
                          NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.google.Chrome" else {
                        throw AnswerError.failed("Chrome lost focus. Tap Shift again.")
                    }
                    await finish(id: id) { try await AnswerEngine.answerScreenshotOnly(image) }
                    return
                }
                if page.error == "Open a regular Chrome webpage." {
                    throw AnswerError.failed("Open a regular Chrome webpage. Local files and private tabs cannot be scanned. Use the localhost practice page in a regular Chrome window.")
                }
                if let error = page.error { throw AnswerError.failed(error) }
                guard let clips = page.audio, !clips.isEmpty, let question = page.question, !question.isEmpty else {
                    throw AnswerError.failed("Missing question or audio. No answer requested.")
                }
                let info = clips.map(\.label).joined(separator: " · ")
                display = .audioProgress(info + "\nAudio attached · GPT-6.3 Astra via OpenRouter")
                publish()
                let result = try await AnswerEngine.listen(question: question, clips: clips)
                guard id == solveID, !Task.isCancelled else { return }
                lastListeningDetails = result.details(info + " · GPT-6.3 Astra", hint: false)
                let tip = result.details("Suggestion only · " + info + " · GPT-6.3 Astra")
                if let selected = result.selectedLetters {
                    let text = try AnswerEngine.selectedAnswer(selected, count: result.optionCount)
                    display = copiedResult(text, tip: text + "\n" + tip)
                } else if let letter = result.option(in: question) {
                    guard !letter.isEmpty else { throw AnswerError.failed("Could not match a choice A–F.") }
                    display = .group(title: letter, copy: letter, tip: tip)
                } else {
                    guard result.answer.lowercased() != "unverified" else { throw AnswerError.failed(tip) }
                    display = copiedResult(result.answer, tip: tip)
                }
                steady = display
                armAnswerTimer(audio: true)
                publish()
            } catch {
                guard id == solveID else { return }
                display = .note(AnswerError(error) == .refused ? "Declined" : "!", tip: error.localizedDescription)
                publish()
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                guard id == solveID, !Task.isCancelled else { return }
                display = .idle
                publish()
            }
        }
    }

    func answerFromScreen() {
        invalidateAnswerTimer()
        solveID += 1
        let id = solveID
        display = .working
        publish()
        Task {
            do {
                let image = try await ScreenGrabber.jpeg()
                guard id == solveID else { return }
                enqueueImage(image, id: id)
            } catch {
                guard id == solveID else { return }
                let answer = AnswerError(error)
                showNote(shortLabel(for: answer), tip: answer.localizedDescription, sticky: answer == .needsKey)
            }
        }
    }

    private func solveImage(_ image: Data) {
        invalidateAnswerTimer()
        solveID += 1
        let id = solveID
        display = .working
        publish()
        enqueueImage(image, id: id)
    }

    func copyCurrent() {
        guard let text = copyableText, !text.isEmpty else {
            SettingsWindowController.shared.show()
            return
        }
        guard writeClipboard(text) else { showNote("!", tip: "Copy failed. Click to retry.", sticky: false); return }
        if case .text(let answer, _) = steady {
            steady = .text(answer, copied: true)
            display = steady
            publish()
            armAnswerTimer()
            return
        }
        invalidateAnswerTimer()
        display = .note("Copied", tip: "Copied")
        publish()
        restoreTask?.cancel()
        restoreTask = Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            guard case .note("Copied", _) = display else { return }
            steady = .idle
            display = .idle
            publish()
        }
    }

    private func copiedResult(_ text: String, tip: String) -> BarDisplay {
        let ok = writeClipboard(text)
        return .group(title: ok ? "✓" : "", copy: text, tip: (ok ? "Copied. " : "Copy failed. Click to retry. ") + tip)
    }

    private func writeClipboard(_ text: String) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string) && pasteboard.string(forType: .string) == text
    }

    func showShortcutProblem() {
        showNote("Shortcut", tip: "⌃⌘A is used by another app. ⌘⌥ needs Answer Bar turned on in Privacy & Security → Accessibility and Input Monitoring.", sticky: true)
    }

    private func enqueue(_ text: String, note: String = "", id: Int) {
        let previous = worker
        worker = Task {
            previous?.cancel()
            await previous?.value
            guard id == solveID else { return }
            await finish(text, note: note, id: id)
        }
    }

    private func enqueueImage(_ image: Data, id: Int) {
        let previous = worker
        worker = Task {
            previous?.cancel()
            await previous?.value
            guard id == solveID else { return }
            await finish(id: id) {
                try await AnswerEngine.answer(image: image)
            }
        }
    }

    private func finish(_ text: String, note: String = "", id: Int) async {
        await finish(id: id) {
            try await AnswerEngine.answer(text, note: note)
        }
    }

    private func finish(id: Int, work: @escaping @Sendable () async throws -> SolvedAnswer) async {
        let outcome: Result<SolvedAnswer, AnswerError>
        do {
            let solved = try await withTimeout(seconds: 75, operation: work)
            outcome = .success(solved)
        } catch {
            outcome = .failure(AnswerError(error))
        }
        guard id == solveID else { return }
        switch outcome {
        case .success(let solved):
            apply(solved)
        case .failure(let error):
            showNote(shortLabel(for: error), tip: error.localizedDescription, sticky: error == .needsKey)
        }
    }

    private func apply(_ solved: SolvedAnswer) {
        let items = solved.items.filter { !$0.letter.isEmpty || !$0.answer.isEmpty }
        guard !items.isEmpty else {
            showNote("Error", tip: AnswerError.empty.localizedDescription, sticky: false)
            return
        }
        restoreTask?.cancel()
        let fromShift = audioID == solveID
        guard items.allSatisfy({ !$0.isMultipleChoice || ($0.letter.count == 1 && "ABCDEF".contains($0.letter)) }) else {
            showNote("!", tip: "Could not match a choice A–F.", sticky: false)
            return
        }
        let copy = items.map { $0.isMultipleChoice ? $0.letter : $0.answer }.joined(separator: "\n")
        let tip = items.map { $0.isMultipleChoice ? $0.letter + ". " + $0.answer : $0.answer }.joined(separator: "\n")
        if items.count == 1 && items[0].isMultipleChoice {
            steady = .group(title: items[0].letter, copy: copy, tip: tip + "\nClick to copy.")
        } else if copy.hasPrefix("Audio needed") {
            showNote("!", tip: copy, sticky: false)
            return
        } else {
            steady = copiedResult(copy, tip: tip)
        }
        display = steady
        publish()
        armAnswerTimer(audio: fromShift)
    }

    private func armAnswerTimer(audio: Bool = false) {
        answerGeneration += 1
        let generation = answerGeneration
        dismissTask?.cancel()
        dismissTask = Task {
            try? await Task.sleep(nanoseconds: audio ? 8_000_000_000 : 10_000_000_000)
            guard !Task.isCancelled, generation == answerGeneration else { return }
            if audio && StatusItemController.shared.fadeAnswerOut() {
                try? await Task.sleep(nanoseconds: 180_000_000)
            }
            guard !Task.isCancelled, generation == answerGeneration else { return }
            steady = .idle
            switch display {
            case .letter, .text, .group:
                display = .idle
                publish()
            default:
                break
            }
        }
    }

    private func invalidateAnswerTimer() {
        answerGeneration += 1
        dismissTask?.cancel()
    }

    private func showNote(_ title: String, tip: String, sticky: Bool) {
        display = .note(title, tip: tip)
        publish()
        restoreTask?.cancel()
        guard !sticky else { return }
        let token = display
        restoreTask = Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled, display == token else { return }
            display = steady
            publish()
        }
    }

    private func shortLabel(for error: AnswerError) -> String {
        switch error {
        case .intelligenceDisabled, .deviceNotEligible, .modelNotReady:
            "Model"
        case .refused:
            "Declined"
        case .needsKey:
            "Key"
        case .failed(let message) where message.localizedCaseInsensitiveContains("key") || message.localizedCaseInsensitiveContains("screen"):
            message.localizedCaseInsensitiveContains("screen") ? "Screen" : "Key"
        default:
            "Error"
        }
    }

    private func publish() {
        StatusItemController.shared.apply()
        let line: String
        switch display {
        case .idle:
            line = audioMode ? "audio ready" : "idle"
        case .working:
            line = "working"
        case .audioProgress:
            line = "audio working"
        case .letter(let letter, let choice):
            line = "letter \(letter)\n\(choice)"
        case .text(_, let copied):
            line = copied ? "text copied" : "text copy"
        case .group(let title, _, _):
            line = title == "✓" ? "text copied" : "group \(title)"
        case .note(let title, let tip):
            line = "note \(title)\n\(tip)"
        }
        // Keep one diagnostic through idle transitions, without saving quiz content.
        let statusURL = SupportDirectory.url.appendingPathComponent("last-request.txt")
        let diagnostic: String?
        switch display {
        case .group(let title, _, _):
            diagnostic = title.isEmpty ? "Clipboard unavailable" : "Rendered result"
        case .note(let title, let tip):
            if title == "Copied" { diagnostic = nil }
            else {
                let known = ["Matching incomplete", "Invalid selection", "No answer returned", "That OpenRouter key was rejected", "Pictures need an OpenRouter key", "Couldn’t find a screen", "Couldn’t read the screen capture", "Couldn’t read the answer", "Couldn’t read the listening result", "Open a regular Chrome webpage", "Could not match a choice", "The model declined", "Allow Answer Bar", "Chrome lost focus", "Return to Chrome", "No player found", "Enable Answer Bar Audio", "Couldn’t read", "OpenRouter", "That took too long", "No audio URL", "Clip unreadable", "Audio needed", "No accessible audio"]
                if let range = tip.range(of: #"^(OpenRouter HTTP |Network error )-?[0-9]+"#, options: .regularExpression) {
                    diagnostic = String(tip[range])
                } else {
                    diagnostic = known.first(where: { tip.hasPrefix($0) }) ?? "Request issue · " + title
                }
            }
        default: diagnostic = nil
        }
        if let diagnostic {
            try? (ISO8601DateFormatter().string(from: Date()) + " " + diagnostic).write(to: statusURL, atomically: true, encoding: .utf8)
        }
        let url = SupportDirectory.url.appendingPathComponent("last.txt")
        try? line.write(to: url, atomically: true, encoding: .utf8)
    }
}

enum SupportDirectory {
    static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("AnswerBar", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

private func withTimeout<T: Sendable>(
    seconds: Double,
    operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw AnswerError.timedOut
        }
        guard let result = try await group.next() else { throw AnswerError.timedOut }
        group.cancelAll()
        return result
    }
}
