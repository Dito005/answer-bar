import Foundation

// Text-only cross-check. A title and artist match is not acoustic identification.
actor RecordingLookup {
    static let shared = RecordingLookup()
    private var next = Date.distantPast
    private func fetch(_ path: String, _ query: [String:String]) async throws -> [String:Any] {
        let slot = max(Date(),next)
        next = slot.addingTimeInterval(1.1)
        try await Task.sleep(nanoseconds:UInt64(max(0,slot.timeIntervalSinceNow)*1e9))
        var c = URLComponents(string:"https://musicbrainz.org/ws/2/recording/"+path)!
        c.queryItems = query.sorted { $0.key > $1.key }.map { URLQueryItem(name:$0.key,value:$0.value) } + [URLQueryItem(name:"fmt",value:"json")]
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        var request = URLRequest(url:c.url!,timeoutInterval:7)
        request.setValue("AnswerBar/1.3 (macOS listening study)",forHTTPHeaderField:"User-Agent")
        for attempt in 0...1 {
            let (data,response) = try await URLSession.shared.data(for:request)
            guard let http=response as? HTTPURLResponse else {throw URLError(.badServerResponse)}
            if http.statusCode==200,let obj=try JSONSerialization.jsonObject(with:data) as? [String:Any] {return obj}
            guard attempt==0, http.statusCode==503 || http.statusCode==429 else{break}
            let retry = Double(http.value(forHTTPHeaderField:"Retry-After") ?? "") ?? 2.5
            if retry > 5 {break}
            let retryAt=max(next,Date().addingTimeInterval(max(2.5,retry)))
            next=retryAt.addingTimeInterval(1.1)
            try await Task.sleep(nanoseconds:UInt64(max(0,retryAt.timeIntervalSinceNow)*1e9))
        }
        throw URLError(.badServerResponse)
    }
    private func normalized(_ value:String) -> String {
        value.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:Locale(identifier:"en_US_POSIX")).filter{$0.isLetter || $0.isNumber}
    }
    func verify(title:String, artist:String) async -> String? {
        for term in [title,artist] {
            guard (2...95).contains(term.count),term.range(of:#"[^\p{L}\p{N} .,'’&!()?-]"#,options:.regularExpression)==nil,
                  !["unknown","unidentified","unverified","none","uncertain","na","notavailable","notknown"].contains(normalized(term)) else{return nil}
        }
        do {
            let r=try await fetch("",["query":"recording:\"\(title)\" AND artist:\"\(artist)\"","limit":"30"])
            guard let items=r["recordings"] as? [[String:Any]] else{return nil}
            let hits=items.filter { item in
                let credits=item["artist-credit"] as? [[String:Any]] ?? []
                return normalized(item["title"] as? String ?? "")==normalized(title)
                    && credits.contains(where:{ normalized($0["name"] as? String ?? "")==normalized(artist) })
            }
            guard !hits.isEmpty else{return nil}
            let label="MusicBrainz lists this title and artist"
            let studio=hits.filter{($0["disambiguation"] as? String ?? "").isEmpty && !($0["video"] as? Bool ?? false)}
            guard studio.count==1,items.count<30,let id=studio.first?["id"] as? String,UUID(uuidString:id) != nil else{return label+" · Version unverified"}
            guard let details=try? await fetch(id,["inc":"artist-rels"]), let rels=details["relations"] as? [[String:Any]] else{return label+" · Version unverified"}
            let fields=rels.compactMap { rel -> String? in
                guard let role=rel["type"] as? String,["producer","vocal","instrument"].contains(role),
                    let person=rel["artist"] as? [String:Any],let name=person["name"] as? String else{return nil}
                let types = (rel["attributes"] as? [String] ?? []).joined(separator:" ")
                return (types.isEmpty ? role : types+" "+role)+" — "+name
            }
            return ([label+" · Possible version"] + fields.prefix(6)).joined(separator:"\n")
        } catch {return "MusicBrainz unavailable · Recording credits unverified"}
    }
}
