import Foundation

enum ThinkTagStripper {
    private static let closedTagRegex = try! NSRegularExpression(
        pattern: #"<(think|thought|thinking|reasoning)>[\s\S]*?</\1>"#,
        options: [.caseInsensitive]
    )
    private static let unclosedTagRegex = try! NSRegularExpression(
        pattern: #"<(think|thought|thinking|reasoning)>[\s\S]*$"#,
        options: [.caseInsensitive]
    )

    static func strip(_ raw: String) -> String {
        var result = raw
        let range1 = NSRange(result.startIndex..<result.endIndex, in: result)
        result = closedTagRegex.stringByReplacingMatches(in: result, options: [], range: range1, withTemplate: "")
        let range2 = NSRange(result.startIndex..<result.endIndex, in: result)
        result = unclosedTagRegex.stringByReplacingMatches(in: result, options: [], range: range2, withTemplate: "")
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Stateful streaming filter that suppresses `<think>...</think>` blocks (including split tag boundaries)
/// so reasoning content never flashes in the UI during SSE streaming.
struct StreamingThinkTagFilter: Sendable {
    private static let openTags = ["<think>", "<thought>", "<thinking>", "<reasoning>"]
    private static let closeTags = ["</think>", "</thought>", "</thinking>", "</reasoning>"]

    private var buffer = ""
    private var insideTagName: String?
    private var hasEmittedAnyText = false

    mutating func process(chunk: String) -> String {
        guard !chunk.isEmpty else { return "" }
        buffer.append(chunk)
        var emitted = ""

        while !buffer.isEmpty {
            if let tagName = insideTagName {
                let closeTag = "</\(tagName)>"
                if let range = buffer.range(of: closeTag, options: [.caseInsensitive]) {
                    buffer.removeSubrange(buffer.startIndex..<range.upperBound)
                    insideTagName = nil
                    // Trim leading whitespace right after closing think tag if nothing emitted yet
                    if !hasEmittedAnyText {
                        buffer = String(buffer.drop(while: { $0.isWhitespace || $0.isNewline }))
                    }
                    continue
                } else {
                    // Keep only enough tail chars to match a potentially split closeTag
                    let keep = closeTag.count - 1
                    if buffer.count > keep {
                        buffer.removeFirst(buffer.count - keep)
                    }
                    break
                }
            } else {
                // Find earliest open tag
                var earliestRange: Range<String.Index>?
                var earliestName: String?
                for tag in Self.openTags {
                    if let r = buffer.range(of: tag, options: [.caseInsensitive]) {
                        if earliestRange == nil || r.lowerBound < earliestRange!.lowerBound {
                            earliestRange = r
                            earliestName = String(tag.dropFirst().dropLast())
                        }
                    }
                }

                if let range = earliestRange, let name = earliestName {
                    let prefix = String(buffer[..<range.lowerBound])
                    if !prefix.isEmpty {
                        emitted.append(prefix)
                        hasEmittedAnyText = true
                    }
                    buffer.removeSubrange(buffer.startIndex..<range.upperBound)
                    insideTagName = name
                    continue
                }

                // Check for a partial `<` opening tag at the tail of buffer
                if let lastLT = buffer.lastIndex(of: "<") {
                    let tail = String(buffer[lastLT...]).lowercased()
                    let couldBeOpenTag = Self.openTags.contains { $0.hasPrefix(tail) }
                    if couldBeOpenTag {
                        let safePrefix = String(buffer[..<lastLT])
                        if !safePrefix.isEmpty {
                            emitted.append(safePrefix)
                            hasEmittedAnyText = true
                        }
                        buffer = String(buffer[lastLT...])
                        break
                    }
                }

                emitted.append(buffer)
                hasEmittedAnyText = true
                buffer.removeAll()
            }
        }

        return emitted
    }

    mutating func flush() -> String {
        guard insideTagName == nil else {
            buffer.removeAll()
            return ""
        }
        let remaining = buffer
        buffer.removeAll()
        return remaining
    }
}
