import Foundation
struct TabAudio { struct Clip { let data: String } }
enum AnswerError: Error { case failed(String) }
@main struct Test {
    static func main() async throws {
        let example = #"{"answer":"A. Noise","explanation":"No pitch","evidence":"Hiss","uncertainty":"Low","audible":true}"#
        let r = try ListeningResult.parse(example)
        precondition(r.shortAnswer == "A")
        precondition((try? ListeningResult.parse(example.replacingOccurrences(of:"true",with:"false"))) == nil)
        let c = ListeningCache()
        let clip = TabAudio.Clip(data:"123")
        _ = try await c.resolve(question:"?",clips:[clip],model:"test"){r}
        _ = try await c.resolve(question:"?",clips:[clip],model:"test"){fatalError()}
        let miss = try? await c.resolve(question:"??",clips:[clip],model:"test"){ throw AnswerError.failed("test") }
        precondition(miss == nil)
        print("Evidence validation and cache hit/miss passed")
    }
}
