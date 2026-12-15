import AppKit
import PDFKit

struct KnowledgeFile: Equatable {
    var id: String
    var name: String
}

enum KnowledgeError: LocalizedError {
    case unreadable

    var errorDescription: String? {
        "That file has no text Answer Bar can read. Use text, Markdown, RTF, or PDF."
    }
}

enum KnowledgeStore {
    private static let lock = NSLock()
    private static let fullLimit = 180_000

    static var files: [KnowledgeFile] {
        lock.lock()
        defer { lock.unlock() }
        return load()
    }

    static func add(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let text = extract(url).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw KnowledgeError.unreadable }
        let clipped = text.count > 400_000 ? String(text.prefix(400_000)) : text
        let id = UUID().uuidString
        let ext = url.pathExtension.isEmpty ? "txt" : url.pathExtension
        let stored = directory.appendingPathComponent("\(id).\(ext)")
        let extracted = directory.appendingPathComponent("\(id).extracted.txt")
        try FileManager.default.copyItem(at: url, to: stored)
        try clipped.write(to: extracted, atomically: true, encoding: .utf8)

        lock.lock()
        defer { lock.unlock() }
        var items = load()
        let replaced = items.filter { $0.name == url.lastPathComponent }
        items.removeAll { $0.name == url.lastPathComponent }
        items.append(KnowledgeFile(id: id, name: url.lastPathComponent))
        do {
            try save(items)
        } catch {
            try? FileManager.default.removeItem(at: stored)
            try? FileManager.default.removeItem(at: extracted)
            throw error
        }
        for old in replaced {
            deleteStoredFiles(id: old.id)
        }
    }

    static func remove(id: String) {
        lock.lock()
        defer { lock.unlock() }
        var items = load()
        items.removeAll { $0.id == id }
        try? save(items)
        deleteStoredFiles(id: id)
    }

    static func context(matching question: String?, characterLimit: Int = fullLimit) -> String {
        lock.lock()
        let items = load()
        let parts: [(String, String)] = items.compactMap { item in
            let url = directory.appendingPathComponent("\(item.id).extracted.txt")
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return (item.name, trimmed)
        }
        lock.unlock()
        guard !parts.isEmpty else { return "" }
        let combined = parts.map { "FILE: \($0.0)\n\($0.1)" }.joined(separator: "\n\n")
        if combined.count <= characterLimit { return combined }
        return retrieve(parts, question: question, limit: characterLimit)
    }

    private static var directory: URL {
        let url = SupportDirectory.url.appendingPathComponent("Knowledge", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static var manifestURL: URL {
        directory.appendingPathComponent("files.json")
    }

    private static func load() -> [KnowledgeFile] {
        guard let data = try? Data(contentsOf: manifestURL),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [[String: String]]
        else { return [] }
        return raw.compactMap { item in
            guard let id = item["id"], let name = item["name"] else { return nil }
            return KnowledgeFile(id: id, name: name)
        }
    }

    private static func save(_ items: [KnowledgeFile]) throws {
        let raw = items.map { ["id": $0.id, "name": $0.name] }
        let data = try JSONSerialization.data(withJSONObject: raw, options: [.prettyPrinted])
        try data.write(to: manifestURL, options: .atomic)
    }

    private static func deleteStoredFiles(id: String) {
        guard let children = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for child in children where child.deletingPathExtension().lastPathComponent == id || child.lastPathComponent.hasPrefix("\(id).") {
            try? FileManager.default.removeItem(at: child)
        }
    }

    private static func extract(_ url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            return PDFDocument(url: url)?.string ?? ""
        }
        if ext == "rtf" || ext == "rtfd" {
            if let attributed = try? NSAttributedString(
                url: url,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            ) {
                return attributed.string
            }
        }
        for encoding in [String.Encoding.utf8, .utf16, .isoLatin1] {
            if let text = try? String(contentsOf: url, encoding: encoding), !looksBinary(text) {
                return text
            }
        }
        return ""
    }

    private static func looksBinary(_ text: String) -> Bool {
        text.prefix(4_000).contains("\0")
    }

    private static func retrieve(_ parts: [(String, String)], question: String?, limit: Int) -> String {
        let terms = tokens(question ?? "")
        var pieces: [(score: Int, order: Int, name: String, text: String)] = []
        var order = 0
        for (name, text) in parts {
            for piece in chunks(text) {
                let words = tokens(piece)
                let score = terms.isEmpty ? 0 : words.intersection(terms).count
                pieces.append((score, order, name, piece))
                order += 1
            }
        }
        pieces.sort { lhs, rhs in
            if lhs.score == rhs.score { return lhs.order < rhs.order }
            return lhs.score > rhs.score
        }
        var used = ""
        var seen = Set<Int>()
        for piece in pieces where piece.score > 0 || terms.isEmpty {
            if seen.contains(piece.order) { continue }
            let block = "FILE: \(piece.name)\n\(piece.text)"
            if used.count + block.count + 2 > limit { continue }
            if !used.isEmpty { used += "\n\n" }
            used += block
            seen.insert(piece.order)
        }
        return used
    }

    private static func chunks(_ text: String) -> [String] {
        var chunks: [String] = []
        var current = ""
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let heading = line.hasPrefix("#")
            if heading, current.count > 500 {
                chunks.append(current)
                current = ""
            }
            current += line + "\n"
            if current.count > 2_400 {
                chunks.append(current)
                current = ""
            }
        }
        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            chunks.append(current)
        }
        return chunks
    }

    private static func tokens(_ text: String) -> Set<String> {
        Set(
            text.lowercased()
                .split { !$0.isLetter && !$0.isNumber }
                .map(String.init)
                .filter { $0.count >= 3 }
        )
    }
}
