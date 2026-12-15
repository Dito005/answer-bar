import CryptoKit
import Foundation

struct ListeningResult: Decodable, Sendable {
    var answer, explanation, evidence, uncertainty: String
    let audible: Bool
    var title, artist, instrument, family, producer, composer: String?
    var reference: String?
    var selectedLetters: [String]?
    var optionCount: Int?
    var choiceLetter: String?
    var isMultipleChoice: Bool?

    func option(in question: String) -> String? {
        let lines = question.components(separatedBy: .newlines)
        var options = [String: String]()
        for line in lines {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard let first = t.first, "ABCDEF".contains(first),
                  let sep = t.dropFirst().first, ".):".contains(sep) else { continue }
            options[String(first)] = t.dropFirst(2).trimmingCharacters(in: .whitespaces)
        }
        let raw = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = options.filter { $0.value.caseInsensitiveCompare(raw) == .orderedSame }
        if matches.count == 1 { return matches.first?.key }
        if isMultipleChoice == false && options.count < 2 { return nil }
        let letter = (choiceLetter ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if letter.count == 1 && "ABCDEF".contains(letter) { return letter }
        if options.count > 1 || isMultipleChoice == true || !letter.isEmpty {
            if let first = raw.first, "ABCDEF".contains(first),
               raw.count == 1 || ".):".contains(raw.dropFirst().first!) { return String(first) }
            return ""
        }
        return nil
    }
    static func familyOf(_ name:String) -> String? {
        let lower=name.lowercased()
        let groups=[("Woodwinds",["saxophone","sax","clarinet","oboe","flute","piccolo","bassoon","english horn","recorder"]),
                    ("Brass",["trumpet","trombone","cornet","tuba","french horn","flugelhorn","euphonium"]),
                    ("Strings",["violin","cello","viola","double bass","harp","guitar","banjo"]),
                    ("Percussion",["timpani","snare drum","vibraphone","marimba","xylophone"])]
        let matches=groups.filter { group in group.1.contains{ lower.range(of:"\\b"+$0+"\\b",options:.regularExpression) != nil } }
        return matches.count==1 ? matches[0].0:nil
    }

    mutating func reconcileFamily(question:String) {
        guard let name=instrument,let correct=Self.familyOf(name) else{return}
        family=correct
        let stem=question.components(separatedBy:"A. ").first?.lowercased() ?? ""
        guard stem.contains("family"),!stem.contains(" not "),!stem.contains("except") else{return}
        func canon(_ s:String)->String {s.lowercased().filter{$0.isLetter}}
        let choices=question.components(separatedBy:.newlines).map{$0.replacingOccurrences(of:#"^\s*[A-H][.)]\s*"#,with:"",options:.regularExpression).trimmingCharacters(in:.whitespaces)}
        let hits=choices.filter{canon($0)==canon(correct)||canon($0)+"s"==canon(correct)}
        guard hits.count==1 else{return}
        if canon(answer) != canon(hits[0]) {
            answer=hits[0]
            explanation="The identified instrument, "+name+", belongs to the "+correct.lowercased()+" family."
            uncertainty="Medium — family follows the proposed instrument. Check its identification."
        }
    }

    static func parse(_ text: String) throws -> ListeningResult {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let result = try? JSONDecoder().decode(Self.self, from: Data(text[start...end].utf8)) else {
            throw AnswerError.failed("Couldn’t read the listening result. Try again.")
        }
        guard result.audible, [result.answer, result.explanation, result.evidence, result.uncertainty].allSatisfy({
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) else {
            throw AnswerError.failed("Insufficient audio evidence. Check the clip and try again.")
        }
        return result
    }

    var shortAnswer: String {
        let clean = answer.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if clean.range(of: #"^[A-H][.)]"#, options: .regularExpression) != nil {
            return String(clean.prefix(1))
        }
        return clean.count > 25 ? String(clean.prefix(24)) + "…" : clean
    }

    func details(_ label: String, hint: Bool = true) -> String {
        var lines = [answer]
        // The question may ask about a later release of the work in the clip.
        let prefix = "Local audio match · "
        let known = (reference ?? "").hasPrefix(prefix)
        var related = false
        if known, let reference {
            let recording = String(reference.dropFirst(prefix.count)).replacingOccurrences(of:"Aligned excerpt · ",with:"")
            let work = recording.components(separatedBy:" | ")[0]
            lines.append("Clip title — " + work)
            if let title, !title.isEmpty {
                func fold(_ text:String) -> String {
                    text.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX")).filter { $0.isLetter || $0.isNumber }
                }
                let a=fold(work), b=fold(title)
                related = !b.isEmpty && !a.contains(b) && !b.contains(a)
                    && !["unknown","unverified","none","null","na"].contains(b)
                if related {lines.append("Related title — " + title)}
            }
        } else if let title, !title.isEmpty {
            lines.append("Possible title — " + title)
        }
        for (field,value) in [(related ? "Related performer" : "Performer",artist),(related ? "Related writer" : "Writer",composer),(related ? "Related producer" : "Producer",producer),("Instrument",instrument),("Family",family)] {
            if let value,!value.isEmpty,!["unknown","none","null","n/a"].contains(value.lowercased()) {lines.append(field+" — "+value)}
        }
        if let reference { lines.append(reference) }
        lines += [explanation,"Heard — "+evidence,"Uncertainty — "+uncertainty,label]
        if hint {lines.append("Click to copy the answer. Right-click for details.")}
        return lines.joined(separator:"\n")
    }
}

actor ListeningCache {
    static let shared = ListeningCache()
    private var entries: [Data:(Date,ListeningResult)] = [:]

    func resolve(question: String, clips: [TabAudio.Clip], model: String,
                 analyze: @Sendable () async throws -> ListeningResult) async throws -> ListeningResult {
        var hash = SHA256()
        for field in [model,question] + clips.map(\.data) {
            hash.update(data: Data(SHA256.hash(data: Data(field.utf8))))
        }
        let key = Data(hash.finalize())
        entries = entries.filter { $0.value.0 > Date() }
        if let found = entries[key] { return found.1 }
        try Task.checkCancellation()
        let result = try await analyze()
        if entries.count >= 12, let first = entries.min(by: { $0.value.0 < $1.value.0 }) {
            entries.removeValue(forKey: first.key)
        }
        entries[key] = (Date().addingTimeInterval(180),result)
        return result
    }
}
