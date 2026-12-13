@preconcurrency import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let translateSelection = Self("translateSelection", default: .init(.d, modifiers: [.option]))
    static let openInputTranslator = Self("openInputTranslator", default: .init(.a, modifiers: [.option]))
    static let ocrTranslate = Self("ocrTranslate", default: .init(.s, modifiers: [.option]))
}

@MainActor
final class HotkeysManager {
    func register(
        onTranslateSelection: @escaping @MainActor () -> Void,
        onOpenInputTranslator: @escaping @MainActor () -> Void,
        onOCRTranslate: @escaping @MainActor () -> Void
    ) {
        KeyboardShortcuts.onKeyUp(for: .translateSelection) {
            Task { @MainActor in
                onTranslateSelection()
            }
        }
        KeyboardShortcuts.onKeyUp(for: .openInputTranslator) {
            Task { @MainActor in
                onOpenInputTranslator()
            }
        }
        KeyboardShortcuts.onKeyUp(for: .ocrTranslate) {
            Task { @MainActor in
                onOCRTranslate()
            }
        }
    }

    func resetToDefaults() {
        KeyboardShortcuts.reset(.translateSelection, .openInputTranslator, .ocrTranslate)
    }
}
