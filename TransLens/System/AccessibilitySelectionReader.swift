import AppKit
import ApplicationServices
import Foundation

@MainActor
final class AccessibilitySelectionReader {
    func readSelectedTextAXOnly() -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        let focusStatus = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        )
        guard focusStatus == .success, let focusedElement = focusedRef else {
            return nil
        }

        // swiftlint:disable:next force_cast
        let axElement = focusedElement as! AXUIElement
        var selectedRef: CFTypeRef?
        let selStatus = AXUIElementCopyAttributeValue(
            axElement,
            kAXSelectedTextAttribute as CFString,
            &selectedRef
        )
        if selStatus == .success, let text = selectedRef as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }

        // Fallback via selected text range + parameterized stringForRange if supported
        var rangeRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(axElement, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
           let rangeVal = rangeRef {
            var extractedRef: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(
                axElement,
                kAXStringForRangeParameterizedAttribute as CFString,
                rangeVal,
                &extractedRef
            ) == .success, let text = extractedRef as? String {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
        }

        return nil
    }

    func readSelectedTextWithClipboardFallback() async -> String? {
        if let axText = readSelectedTextAXOnly() {
            return axText
        }

        guard AXIsProcessTrusted() else {
            return nil
        }

        let pasteboard = NSPasteboard.general
        let savedItems = snapshotPasteboard(pasteboard)
        let beforeCount = pasteboard.changeCount

        postSyntheticCopyShortcut()

        // Poll briefly for target app to update pasteboard
        var copiedText: String?
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(20))
            if pasteboard.changeCount != beforeCount {
                if let text = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !text.isEmpty {
                    copiedText = text
                }
                break
            }
        }

        restorePasteboard(pasteboard, items: savedItems)
        return copiedText
    }

    private func postSyntheticCopyShortcut() {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }
        let cKeyCode: CGKeyCode = 0x08 // 'C'
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: cKeyCode, keyDown: true)
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: cKeyCode, keyDown: false)
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    private struct SavedPasteboardItem {
        var dataByType: [NSPasteboard.PasteboardType: Data]
    }

    private func snapshotPasteboard(_ pasteboard: NSPasteboard) -> [SavedPasteboardItem] {
        guard let items = pasteboard.pasteboardItems else { return [] }
        return items.map { item in
            var map: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    map[type] = data
                }
            }
            return SavedPasteboardItem(dataByType: map)
        }
    }

    private func restorePasteboard(_ pasteboard: NSPasteboard, items: [SavedPasteboardItem]) {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        let restored: [NSPasteboardItem] = items.map { saved in
            let item = NSPasteboardItem()
            for (type, data) in saved.dataByType {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.writeObjects(restored)
    }
}
