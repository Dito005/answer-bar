import Foundation

struct TabAudio: Decodable, Sendable {
    struct Clip: Decodable, Sendable {
        let format: String
        let duration: Double
        let data: String
        var label: String {
            let length = String(format: "%.1f s", duration)
            return "\(format) · \(length)" + (duration > 90 ? " (first 90 s)" : "")
        }
    }
    let progress, detail, error, question: String?
    let audio: [Clip]?

    var needsScreen: Bool {
        if let error { return error == "Highlight the listening question and choices, then retry." }
        return progress == "No player found" || (progress == nil && (audio ?? []).isEmpty)
    }

    static func read(progress: @escaping @MainActor @Sendable (String,String) -> Void) async throws -> TabAudio {
        let process = Process(), pipe = Pipe()
        process.executableURL = SupportDirectory.url.appendingPathComponent("Audio/bridge.py")
        process.arguments = ["request"]
        process.standardOutput = pipe
        try process.run()
        return try await withTaskCancellationHandler {
            try await Task.detached {
                var pending = Data()
                while true {
                    let block = pipe.fileHandleForReading.availableData
                    if block.isEmpty { break }
                    pending.append(block)
                    
                    guard pending.count < 17_000_000 else { break }
                    guard block.contains(10) else { continue }
                    while let end = pending.firstIndex(of: 10) {
                        let item = try JSONDecoder().decode(TabAudio.self, from: pending[..<end])
                        pending = Data(pending[(end+1)...])
                        // The extension otherwise waits 20 seconds for manual playback.
                        if item.progress == "No player found" {
                            if process.isRunning { process.terminate() }
                            return item
                        }
                        if let text = item.progress { await progress(text, item.detail ?? "") }
                        else { return item }
                    }
                }
                throw AnswerError.failed("Enable Answer Bar Audio in Chrome, then try again.")
            }.value
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}

struct SignalCheck {
    let summary: String
    let stationaryNoise: Bool

    init(_ clip: TabAudio.Clip) throws {
        // audio.js supplies 24 kHz mono, signed 16-bit little-endian PCM.
        guard let bytes = Data(base64Encoded: clip.data), bytes.count >= 12044,
              bytes.prefix(4) == Data("RIFF".utf8), bytes[8..<12] == Data("WAVE".utf8),
              bytes[20..<28] == Data([1,0,1,0,192,93,0,0]),
              bytes[34..<40] == Data([16,0,100,97,116,97]) else {
            throw AnswerError.failed("Unexpected audio format. No answer requested.")
        }
        var powers = [Double]()
        var changes = 0, previous = 0.0, product = 0.0, total = 0.0, energy = 0.0
        let count = (bytes.count-44)/2
        bytes.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            for n in 0..<count {
                let v = Double(p.loadUnaligned(fromByteOffset:44+2*n, as:Int16.self))/32768
                if (previous < 0) != (v < 0) { changes += 1 }
                product += previous*v
                previous = v
                energy += v*v
                total += v*v
                if n % 480 == 479 { powers.append(energy/480); energy = 0 }
            }
        }
        let rms = sqrt(total / Double(count))
        guard rms > 0.0001 else { throw AnswerError.failed("Audio is silent or too faint to analyze.") }
        let zcr = Double(changes)/Double(count)
        powers.sort()
        let range = 10*log10((powers[powers.count*9/10]+1e-10)/(powers[powers.count/10]+1e-10))
        stationaryNoise = abs(zcr-0.5)<0.04 && abs(product/total)<0.05 && range<2
        summary = String(format:"%.2f seconds decoded at %.1f dBFS RMS, 20 ms level spread %.1f dB, zero-crossing fraction %.3f.", Double(count)/24000,20*log10(rms),range,zcr)
            + (stationaryNoise ? " Uniform uncorrelated noise consistent with static. No measurable speech envelope." : "")
    }
}

// Summarize a mostly periodic solo line without identifying individual notes.
// Omit weak or inconsistent estimates on noise, speech and dense mixes.
enum ToneProfile {
    static func describe(_ clip: TabAudio.Clip) -> String {
        guard let bytes = Data(base64Encoded: clip.data) else { return "" }
        let count=(bytes.count-44)/6
        guard count>700 else {return ""}
        return bytes.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            analyze(p, count)
        }
    }

    private static func analyze(_ p: UnsafeRawBufferPointer,_ count:Int) -> String {
        var pitch=[Double](), ratios=[Double]()
        var examined=0
        do {
            for start in stride(from: 40, to: count-640, by: max(400,count/90)) {
                var x=[Double](repeating:0,count:640)
                for i in x.indices {
                    let offset=44+(start+i)*6
                    for j in 0...2 {x[i]+=Double(p.loadUnaligned(fromByteOffset:offset+j*2,as:Int16.self))/98304}
                }
                let energy=x.prefix(480).reduce(0){$0+$1*$1}
                if energy<0.02 {continue}
                examined+=1
                var correlations=[Double](repeating:0,count:155)
                for lag in 5...154 {
                    var cross=0.0, shifted=0.0
                    for i in 0..<480 {cross+=x[i]*x[i+lag];shifted+=x[i+lag]*x[i+lag]}
                    correlations[lag]=cross/sqrt(energy*shifted+1e-16)
                }
                let threshold=max(0.77,(correlations.max() ?? 0)*0.93)
                var lag=0
                for i in 6...153 {
                    let v=correlations[i]
                    if v>=threshold && v>correlations[i-1] && v>=correlations[i+1] { lag=i;break }
                }
                if lag==0 {continue}
                let l=correlations[lag-1],c=correlations[lag],r=correlations[lag+1]
                let correction:Double = 0.5*(l-r)/(l-2.0*c+r)
                let hz:Double = 8000.0/(Double(lag)+correction)
                pitch.append(hz)
                if hz>480 {continue}
                var odd=0.0,even=0.0
                for h in 2...7 {
                    let coeff=2*cos(2*Double.pi*hz*Double(h)/8000)
                    var a=0.0,b=0.0
                    for v in x {let next=v+coeff*a-b;b=a;a=next}
                    let power=max(0,a*a+b*b-coeff*a*b)
                    if h%2==0 {even+=power} else {odd+=power}
                }
                if even+odd>0.01 {ratios.append(10*log10((even+1e-8)/(odd+1e-8)))}
            }
        }
        guard pitch.count>=8,pitch.count*2>=examined else {return ""}
        pitch.sort()
        ratios.sort()
        var note=String(format:" Estimated fundamental (10th–90th percentile) %.0f–%.0f Hz across periodic frames.",pitch[pitch.count/10],pitch[pitch.count*9/10])
        if ratios.count>=8 {note+=String(format:" Median power of harmonics 2,4,6 relative to 3,5,7: %+.1f dB.",ratios[ratios.count/2])}
        return note+" Treat these as supporting clues only. Pitch tracking can make octave errors."
    }
}
