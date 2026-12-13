import SwiftUI

struct WordCardView: View {
    let card: WordCard
    let onSpeak: (String, PronunciationService.Accent) -> Void
    let onLookupWord: (String) -> Void

    private var isEnglishWord: Bool {
        card.word.range(of: #"^[A-Za-z]+(?:['-][A-Za-z]+)*$"#, options: .regularExpression) != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Word header
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(card.word)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)

                if let pos = card.partOfSpeech, !pos.isEmpty {
                    Text(pos)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                }

                if let phonetic = card.phonetic, !phonetic.isEmpty {
                    Text(phonetic)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                Spacer(minLength: 4)

                if isEnglishWord {
                    speakButton(label: "美", accent: .us, help: "美式真人发音")
                    speakButton(label: "英", accent: .uk, help: "英式真人发音")
                } else {
                    speakButton(label: "朗读", accent: .us, help: "朗读单词发音")
                }
            }

            // Meaning
            Text(card.meaning)
                .font(.system(size: 14, weight: .medium))
                .lineSpacing(3)
                .foregroundStyle(.primary)
                .textSelection(.enabled)

            // Etymology
            if let etymology = card.etymology, !etymology.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text("词源")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(etymology)
                        .font(.system(size: 12.5))
                        .lineSpacing(2)
                        .foregroundStyle(.primary.opacity(0.9))
                        .textSelection(.enabled)
                }
            }

            // Synonyms
            if let synonyms = card.synonyms, !synonyms.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("同义词")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    FlowChipLayout(spacing: 6) {
                        ForEach(synonyms, id: \.self) { syn in
                            Button {
                                onLookupWord(syn)
                            } label: {
                                Text(syn)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color.accentColor)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 0.5)
                                    )
                            }
                            .buttonStyle(.plain)
                            .help("点击查询 \(syn)")
                        }
                    }
                }
            }

            // Antonyms
            if let antonyms = card.antonyms, !antonyms.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("反义词")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    FlowChipLayout(spacing: 6) {
                        ForEach(antonyms, id: \.self) { ant in
                            Button {
                                onLookupWord(ant)
                            } label: {
                                Text(ant)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.primary.opacity(0.85))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 0.5)
                                    )
                            }
                            .buttonStyle(.plain)
                            .help("点击查询 \(ant)")
                        }
                    }
                }
            }

            // Examples
            if let examples = card.examples, !examples.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("例句")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    ForEach(examples) { ex in
                        HStack(alignment: .top, spacing: 8) {
                            Rectangle()
                                .fill(Color.accentColor.opacity(0.5))
                                .frame(width: 2)
                                .cornerRadius(1)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ex.source)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)
                                if !ex.translation.isEmpty {
                                    Text(ex.translation)
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func speakButton(label: String, accent: PronunciationService.Accent, help: String) -> some View {
        Button {
            onSpeak(card.word, accent)
        } label: {
            HStack(spacing: 2) {
                Text(label)
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 10))
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct FlowChipLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 360
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += rowHeight + spacing
                rowHeight = 0
            }
            currentX += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: currentY + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: currentX, y: currentY), proposal: ProposedViewSize(size))
            currentX += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
