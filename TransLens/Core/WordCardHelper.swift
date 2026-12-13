import Foundation

enum WordCardHelper {
    private static let trimCharacterSet: CharacterSet = {
        var set = CharacterSet.punctuationCharacters
        set.formUnion(.symbols)
        set.formUnion(.whitespacesAndNewlines)
        return set
    }()

    private static let camelCaseRegex = try! NSRegularExpression(pattern: #"[a-z][A-Z]|[A-Z]{2}[a-z]"#)
    private static let invalidCharsRegex = try! NSRegularExpression(pattern: #"[0-9_/@#$%^&*=+<>|\\~:\[\]{}()]"#)
    private static let validWordRegex = try! NSRegularExpression(
        pattern: #"^[A-Za-zÀ-ÖØ-öø-ÿ]+(?:['’-][A-Za-zÀ-ÖØ-öø-ÿ]+)*$"#
    )

    static func extractSingleWord(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: trimCharacterSet)
        guard trimmed.count >= 2, trimmed.count <= 36 else { return nil }
        if trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) != nil { return nil }

        let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        if invalidCharsRegex.firstMatch(in: trimmed, options: [], range: nsRange) != nil {
            return nil
        }
        if camelCaseRegex.firstMatch(in: trimmed, options: [], range: nsRange) != nil {
            return nil
        }
        guard validWordRegex.firstMatch(in: trimmed, options: [], range: nsRange) != nil else {
            return nil
        }
        let hyphenCount = trimmed.filter { $0 == "-" }.count
        if hyphenCount > 2 { return nil }
        return trimmed
    }

    static func buildWordCardPrompt(targetLanguage: TargetLanguage, options: WordCardOptions) -> String {
        var fields: [String] = [
            "\"m\": concise translation/meaning in \(targetLanguage.shortName) (1-2 lines max)",
            "\"pos\": brief part of speech (e.g. \"n.\", \"v.\", \"adj.\")",
        ]
        if options.showPhonetic {
            fields.append("\"ph\": IPA phonetic transcription (e.g. \"/wɜːrd/\")")
        }
        if options.showEtymology {
            fields.append("\"et\": brief etymology/root breakdown in \(targetLanguage.shortName) (1 short sentence)")
        }
        if options.showSynonyms {
            fields.append("\"syn\": array of 2-4 concise synonyms in the source language")
        }
        if options.showAntonyms {
            fields.append("\"ant\": array of 1-3 concise antonyms in the source language (or [] if none)")
        }
        if options.showExamples {
            fields.append("\"ex\": array of 1-2 short examples [{\"s\":\"source sentence\",\"t\":\"\(targetLanguage.shortName) translation\"}]")
        }

        return [
            "Act as a concise bilingual dictionary for the single word into \(targetLanguage.shortName).",
            "Reply ONLY with a compact JSON object containing ONLY these keys: { \(fields.joined(separator: ", ")) }.",
            "No markdown fences, no extra keys, no commentary.",
        ].joined(separator: " ")
    }

    static func parseJsonObject(_ raw: String) throws -> [String: Any] {
        var content = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if content.hasPrefix("```") {
            if let regex = try? NSRegularExpression(pattern: #"^```(?:json)?\s*"#, options: [.caseInsensitive]) {
                let r = NSRange(content.startIndex..<content.endIndex, in: content)
                content = regex.stringByReplacingMatches(in: content, options: [], range: r, withTemplate: "")
            }
            if content.hasSuffix("```") {
                content = String(content.dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        if let data = content.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }

        if let start = content.firstIndex(of: "{"),
           let end = content.lastIndex(of: "}"),
           end > start {
            let slice = String(content[start...end])
            if let data = slice.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                return obj
            }
        }

        throw TranslationError.invalidResponse("模型返回格式不是有效的 JSON")
    }

    static func normalizeWordCard(word: String, parsed: [String: Any], options: WordCardOptions) -> WordCard? {
        let meaning = stringValue(parsed["m"] ?? parsed["meaning"] ?? parsed["translation"])
        guard !meaning.isEmpty else { return nil }

        var card = WordCard(word: word, meaning: meaning)
        let pos = stringValue(parsed["pos"] ?? parsed["partOfSpeech"])
        if !pos.isEmpty { card.partOfSpeech = pos }

        if options.showPhonetic {
            let ph = stringValue(parsed["ph"] ?? parsed["phonetic"])
            if !ph.isEmpty { card.phonetic = ph }
        }
        if options.showEtymology {
            let et = stringValue(parsed["et"] ?? parsed["etymology"])
            if !et.isEmpty { card.etymology = et }
        }
        if options.showSynonyms, let arr = (parsed["syn"] ?? parsed["synonyms"]) as? [Any] {
            let syn = arr.map { stringValue($0) }
                .filter { !$0.isEmpty && $0.lowercased() != word.lowercased() }
                .prefix(5)
            if !syn.isEmpty { card.synonyms = Array(syn) }
        }
        if options.showAntonyms, let arr = (parsed["ant"] ?? parsed["antonyms"]) as? [Any] {
            let ant = arr.map { stringValue($0) }
                .filter { !$0.isEmpty && $0.lowercased() != word.lowercased() }
                .prefix(5)
            if !ant.isEmpty { card.antonyms = Array(ant) }
        }
        if options.showExamples, let arr = (parsed["ex"] ?? parsed["examples"]) as? [Any] {
            let examples: [WordCardExample] = arr.compactMap { item in
                guard let dict = item as? [String: Any] else { return nil }
                let src = stringValue(dict["s"] ?? dict["source"])
                guard !src.isEmpty else { return nil }
                let dst = stringValue(dict["t"] ?? dict["translation"])
                return WordCardExample(source: src, translation: dst)
            }
            if !examples.isEmpty { card.examples = Array(examples.prefix(2)) }
        }
        return card
    }

    private static func stringValue(_ raw: Any?) -> String {
        (raw as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

actor FreeDictionaryClient {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchWordCard(word: String, meaning: String, options: WordCardOptions) async -> WordCard? {
        guard word.range(of: #"^[A-Za-z]+(?:['-][A-Za-z]+)*$"#, options: .regularExpression) != nil else {
            return nil
        }
        guard let encoded = word.lowercased().addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.dictionaryapi.dev/api/v2/entries/en/\(encoded)") else {
            return nil
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 3.5

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            guard let array = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let entry = array.first else {
                return nil
            }

            var card = WordCard(word: word, meaning: meaning)

            if options.showPhonetic {
                var ph = (entry["phonetic"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if ph.isEmpty, let phonetics = entry["phonetics"] as? [[String: Any]] {
                    ph = phonetics
                        .compactMap { ($0["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .first { !$0.isEmpty } ?? ""
                }
                if !ph.isEmpty { card.phonetic = ph }
            }

            let meanings = entry["meanings"] as? [[String: Any]] ?? []
            if let firstPos = meanings.compactMap({ $0["partOfSpeech"] as? String }).first, !firstPos.isEmpty {
                card.partOfSpeech = firstPos
            }

            if options.showEtymology,
               let origin = entry["origin"] as? String,
               !origin.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                card.etymology = origin.trimmingCharacters(in: .whitespacesAndNewlines)
            }

            var synSet: [String] = []
            var antSet: [String] = []
            var examples: [WordCardExample] = []

            for m in meanings {
                if let syns = m["synonyms"] as? [String] {
                    for s in syns {
                        let clean = s.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty,
                           clean.lowercased() != word.lowercased(),
                           !synSet.contains(clean),
                           synSet.count < 4 {
                            synSet.append(clean)
                        }
                    }
                }
                if let ants = m["antonyms"] as? [String] {
                    for a in ants {
                        let clean = a.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty,
                           clean.lowercased() != word.lowercased(),
                           !antSet.contains(clean),
                           antSet.count < 4 {
                            antSet.append(clean)
                        }
                    }
                }
                if let defs = m["definitions"] as? [[String: Any]] {
                    for d in defs {
                        if examples.count < 2,
                           let ex = d["example"] as? String,
                           !ex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            examples.append(WordCardExample(source: ex.trimmingCharacters(in: .whitespacesAndNewlines), translation: ""))
                        }
                    }
                }
            }

            if options.showSynonyms, !synSet.isEmpty { card.synonyms = synSet }
            if options.showAntonyms, !antSet.isEmpty { card.antonyms = antSet }
            if options.showExamples, !examples.isEmpty { card.examples = examples }

            let hasDetails = card.phonetic != nil || card.etymology != nil || card.synonyms != nil || card.antonyms != nil || card.examples != nil
            return hasDetails ? card : nil
        } catch {
            return nil
        }
    }
}
