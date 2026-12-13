import Foundation
import ImageIO
import Vision

enum ScreenOCRError: LocalizedError {
    case imageLoadFailed
    case noTextDetected
    case captureFailed(String)

    var errorDescription: String? {
        switch self {
        case .imageLoadFailed:
            return "无法读取截屏图像"
        case .noTextDetected:
            return "未在选区中识别到文字"
        case .captureFailed(let msg):
            return "截屏失败：\(msg)"
        }
    }
}

@MainActor
final class ScreenOCRService {
    func captureAndRecognize() async throws -> String? {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("translens-ocr-\(UUID().uuidString).png")

        defer {
            try? FileManager.default.removeItem(at: tempURL)
        }

        try await runInteractiveScreenCapture(outputURL: tempURL)

        guard FileManager.default.fileExists(atPath: tempURL.path) else {
            // User cancelled with Escape
            return nil
        }

        guard let source = CGImageSourceCreateWithURL(tempURL as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ScreenOCRError.imageLoadFailed
        }

        let recognized = try await Task.detached(priority: .userInitiated) {
            try Self.recognizeText(in: cgImage)
        }.value

        let trimmed = recognized.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ScreenOCRError.noTextDetected
        }
        return trimmed
    }

    private func runInteractiveScreenCapture(outputURL: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = ["-i", "-x", outputURL.path]

            process.terminationHandler = { proc in
                if proc.terminationStatus == 0 || proc.terminationStatus == 1 {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: ScreenOCRError.captureFailed("exit code \(proc.terminationStatus)"))
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: ScreenOCRError.captureFailed(error.localizedDescription))
            }
        }
    }

    private nonisolated static func recognizeText(in image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR", "fr-FR", "de-DE", "es-ES"]

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])

        let observations = request.results ?? []
        let lines = observations.compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }
}
