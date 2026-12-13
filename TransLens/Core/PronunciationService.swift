import AVFoundation
import Foundation

@MainActor
final class PronunciationService: NSObject {
    enum Accent: String, Sendable {
        case us
        case uk
    }

    private let synthesizer = AVSpeechSynthesizer()
    private var audioPlayer: AVAudioPlayer?
    private var audioCache: [String: Data] = [:]
    private var cacheOrder: [String] = []
    private var activeTask: Task<Void, Never>?

    func speak(word: String, accent: Accent = .us) {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        stop()

        let isEnglish = trimmed.range(of: #"^[A-Za-z]+(?:['-][A-Za-z]+)*$"#, options: .regularExpression) != nil
        guard isEnglish else {
            speakWithSystemTTS(trimmed, accent: accent)
            return
        }

        let cacheKey = "\(accent.rawValue):\(trimmed.lowercased())"
        if let cached = audioCache[cacheKey] {
            if playAudioData(cached) { return }
        }

        activeTask = Task { [weak self] in
            guard let self else { return }
            if let data = await Self.fetchWordAudio(word: trimmed, accent: accent) {
                guard !Task.isCancelled else { return }
                self.storeCachedAudio(data, forKey: cacheKey)
                if !self.playAudioData(data) {
                    self.speakWithSystemTTS(trimmed, accent: accent)
                }
            } else {
                guard !Task.isCancelled else { return }
                self.speakWithSystemTTS(trimmed, accent: accent)
            }
        }
    }

    func stop() {
        activeTask?.cancel()
        activeTask = nil
        audioPlayer?.stop()
        audioPlayer = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func playAudioData(_ data: Data) -> Bool {
        do {
            let player = try AVAudioPlayer(data: data)
            player.prepareToPlay()
            audioPlayer = player
            return player.play()
        } catch {
            return false
        }
    }

    private func storeCachedAudio(_ data: Data, forKey key: String) {
        if audioCache[key] == nil, audioCache.count >= 80, let oldest = cacheOrder.first {
            cacheOrder.removeFirst()
            audioCache.removeValue(forKey: oldest)
        }
        if !cacheOrder.contains(key) {
            cacheOrder.append(key)
        }
        audioCache[key] = data
    }

    private func speakWithSystemTTS(_ text: String, accent: Accent) {
        let utterance = AVSpeechUtterance(string: text)
        let targetLang = accent == .uk ? "en-GB" : "en-US"
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.94
        utterance.pitchMultiplier = 1.0
        if let voice = Self.pickNaturalVoice(for: targetLang) {
            utterance.voice = voice
        } else {
            utterance.voice = AVSpeechSynthesisVoice(language: targetLang)
        }
        synthesizer.speak(utterance)
    }

    private static func pickNaturalVoice(for targetLang: String) -> AVSpeechSynthesisVoice? {
        let noveltyPattern = #"albert|bad news|bahh|bells|boing|bubbles|cellos|fred|good news|jester|organ|superstar|trinoids|whisper|wobble|zarvox|kathy|ralph|junior|flo|grandma|grandpa|eddy|reed|rocko|sandy|shelley|espeak"#
        let langPrefix = String(targetLang.prefix(2)).lowercased()
        let exact = targetLang.lowercased()

        let candidates = AVSpeechSynthesisVoice.speechVoices().filter { voice in
            voice.language.lowercased().hasPrefix(langPrefix)
                && voice.name.range(of: noveltyPattern, options: [.regularExpression, .caseInsensitive]) == nil
        }
        guard !candidates.isEmpty else { return nil }

        func score(_ v: AVSpeechSynthesisVoice) -> Int {
            var s = 0
            let name = v.name.lowercased()
            if v.language.lowercased() == exact { s += 30 }
            if v.quality == .premium { s += 90 }
            else if v.quality == .enhanced { s += 70 }
            if name.contains("siri") || name.contains("natural") || name.contains("neural") { s += 80 }
            if name.range(of: #"^(samantha|alex|daniel|karen|moira|aria|jenny|guy|ava|allison|serena|oliver)\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
                s += 60
            }
            return s
        }

        return candidates.max { score($0) < score($1) }
    }

    private static func fetchAudioBytes(from url: URL, timeout: TimeInterval = 4.5) async -> Data? {
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "audio/mpeg").lowercased()
            guard ct.hasPrefix("audio/") || ct.contains("octet-stream") else {
                return nil
            }
            guard data.count >= 500 else { return nil }
            return data
        } catch {
            return nil
        }
    }

    private static func fetchWordAudio(word: String, accent: Accent) async -> Data? {
        let youdaoType = accent == .uk ? "1" : "2"
        if let encoded = word.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "https://dict.youdao.com/dictvoice?audio=\(encoded)&type=\(youdaoType)"),
           let data = await fetchAudioBytes(from: url) {
            return data
        }

        if let encodedPath = word.lowercased().addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
           let dictUrl = URL(string: "https://api.dictionaryapi.dev/api/v2/entries/en/\(encodedPath)") {
            var req = URLRequest(url: dictUrl)
            req.timeoutInterval = 4.0
            if let (data, response) = try? await URLSession.shared.data(for: req),
               let http = response as? HTTPURLResponse,
               (200..<300).contains(http.statusCode),
               let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
               let phonetics = entries.first?["phonetics"] as? [[String: Any]] {
                let urls = phonetics.compactMap { ($0["audio"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                let preferred = urls.first { $0.lowercased().contains("-\(accent.rawValue).") } ?? urls.first
                if var preferred {
                    if preferred.hasPrefix("//") { preferred = "https:\(preferred)" }
                    if let audioUrl = URL(string: preferred) {
                        return await fetchAudioBytes(from: audioUrl)
                    }
                }
            }
        }
        return nil
    }
}
