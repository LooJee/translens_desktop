import Foundation
import NaturalLanguage

enum LanguageDetector {
    static func isAlreadyTargetLanguage(_ text: String, target: TargetLanguage) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        var han = 0
        var latin = 0
        var kana = 0
        var hangul = 0

        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v) {
                han += 1
            } else if (0x0041...0x005A).contains(v) || (0x0061...0x007A).contains(v) {
                latin += 1
            } else if (0x3040...0x30FF).contains(v) {
                kana += 1
            } else if (0xAC00...0xD7AF).contains(v) {
                hangul += 1
            }
        }

        switch target {
        case .zhHans, .zhHant:
            let total = han + latin + kana + hangul
            return han >= 4 && total > 0 && Double(han) / Double(total) >= 0.65 && kana == 0 && hangul == 0
        case .en:
            return latin >= 4 && han == 0 && kana == 0 && hangul == 0
        case .ja:
            return kana >= 3 && latin <= han + kana
        case .ko:
            let total = hangul + latin + han
            return hangul >= 3 && total > 0 && Double(hangul) / Double(total) >= 0.6
        case .fr:
            return matchesNLLanguage(trimmed, expected: .french)
        case .de:
            return matchesNLLanguage(trimmed, expected: .german)
        case .es:
            return matchesNLLanguage(trimmed, expected: .spanish)
        }
    }

    static func resolveTargetLanguage(
        for text: String,
        primary: TargetLanguage,
        secondary: TargetLanguage,
        autoSwap: Bool
    ) -> TargetLanguage {
        guard autoSwap, primary != secondary else { return primary }
        if isAlreadyTargetLanguage(text, target: primary) {
            return secondary
        }
        return primary
    }

    private static func matchesNLLanguage(_ text: String, expected: NLLanguage) -> Bool {
        guard text.count >= 8 else { return false }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 1)
        guard let top = hypotheses.first else { return false }
        return top.key == expected && top.value >= 0.65
    }
}
