import AppKit
import ApplicationServices
import Foundation

@MainActor
final class AccessibilitySelectionReader {
    private var enhancedPIDs: Set<pid_t> = []

    private static let ignoredControlRoles: Set<String> = [
        "AXTitleBar",
        "AXButton",
        "AXScrollBar",
        "AXSlider",
        "AXValueIndicator",
        "AXSplitter",
        "AXMenuBarItem",
        "AXTabButton",
        "AXToolbar",
        "AXCloseButton",
        "AXMinimizeButton",
        "AXZoomButton",
        "AXPopUpButton",
        "AXCheckBox",
        "AXRadioButton",
    ]

    static func isIgnoredControlRole(_ role: String) -> Bool {
        ignoredControlRoles.contains(role)
    }

    func readSelectedTextAXOnly(at screenPoint: NSPoint? = nil) -> String? {
        guard AXIsProcessTrusted() else { return nil }

        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let pid = frontPID {
            enableManualAccessibilityIfNeeded(for: pid)

            let appElement = AXUIElementCreateApplication(pid)
            if let focused = copyElementAttribute(appElement, attribute: kAXFocusedUIElementAttribute as String),
               let text = extractSelectedText(from: focused) {
                return text
            }
        }

        let systemWide = AXUIElementCreateSystemWide()
        if let focused = copyElementAttribute(systemWide, attribute: kAXFocusedUIElementAttribute as String),
           let text = extractSelectedText(from: focused) {
            return text
        }

        if let screenPoint, let pid = frontPID {
            let cgPoint = convertAppKitPointToCG(screenPoint)
            let appElement = AXUIElementCreateApplication(pid)
            var hitElement: AXUIElement?
            if AXUIElementCopyElementAtPosition(appElement, Float(cgPoint.x), Float(cgPoint.y), &hitElement) == .success,
               let hit = hitElement,
               let text = extractSelectedText(from: hit) {
                return text
            }
        }

        return nil
    }

    func readSelectedTextForHover(
        at screenPoint: NSPoint? = nil,
        allowClipboardFallback: Bool
    ) async -> String? {
        if let axText = readSelectedTextAXOnly(at: screenPoint) {
            return axText
        }

        guard allowClipboardFallback,
              AXIsProcessTrusted(),
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              isCopyMenuItemEnabled(for: pid) else {
            return nil
        }

        return await readSelectedTextWithClipboardFallback()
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

    func focusedWindowFrame(for pid: pid_t) -> CGRect? {
        guard AXIsProcessTrusted() else { return nil }
        let appElement = AXUIElementCreateApplication(pid)
        guard let windowElement = copyElementAttribute(appElement, attribute: kAXFocusedWindowAttribute as String) else {
            return nil
        }

        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(windowElement, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(windowElement, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef,
              let sizeVal = sizeRef,
              CFGetTypeID(posVal) == AXValueGetTypeID(),
              CFGetTypeID(sizeVal) == AXValueGetTypeID() else {
            return nil
        }

        var point = CGPoint.zero
        var size = CGSize.zero
        // swiftlint:disable:next force_cast
        AXValueGetValue(posVal as! AXValue, .cgPoint, &point)
        // swiftlint:disable:next force_cast
        AXValueGetValue(sizeVal as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }

    func isNonTextControlAt(screenPoint: NSPoint, pid: pid_t) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let cgPoint = convertAppKitPointToCG(screenPoint)
        let appElement = AXUIElementCreateApplication(pid)
        var hitElement: AXUIElement?
        guard AXUIElementCopyElementAtPosition(appElement, Float(cgPoint.x), Float(cgPoint.y), &hitElement) == .success,
              let hit = hitElement else {
            return false
        }
        var roleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(hit, kAXRoleAttribute as CFString, &roleRef) == .success,
           let role = roleRef as? String {
            return Self.isIgnoredControlRole(role)
        }
        return false
    }

    func isCopyMenuItemEnabled(for pid: pid_t) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let appElement = AXUIElementCreateApplication(pid)
        guard let menuBar = copyElementAttribute(appElement, attribute: kAXMenuBarAttribute as String) else {
            return false
        }
        return findEnabledCopyMenuItem(in: menuBar, depth: 0)
    }

    // MARK: - Private AX Helpers

    private func enableManualAccessibilityIfNeeded(for pid: pid_t) {
        guard !enhancedPIDs.contains(pid) else { return }
        enhancedPIDs.insert(pid)
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    private func copyElementAttribute(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &ref) == .success,
              let value = ref,
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        // swiftlint:disable:next force_cast
        return (value as! AXUIElement)
    }

    private func extractSelectedText(from element: AXUIElement) -> String? {
        // Strategy 1: Standard kAXSelectedTextAttribute
        var selectedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selectedRef) == .success,
           let text = selectedRef as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }

        // Strategy 2: Range + AXStringForRange
        var rangeRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
           let rangeVal = rangeRef {
            var extractedRef: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(
                element,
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

        // Strategy 3: WebKit / Safari / Notes / Mail AXSelectedTextMarkerRange + AXStringForTextMarkerRange
        var markerRangeRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, "AXSelectedTextMarkerRange" as CFString, &markerRangeRef) == .success,
           let markerRange = markerRangeRef {
            var extractedRef: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(
                element,
                "AXStringForTextMarkerRange" as CFString,
                markerRange,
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

    private func findEnabledCopyMenuItem(in element: AXUIElement, depth: Int) -> Bool {
        guard depth <= 4 else { return false }

        var cmdCharRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXMenuItemCmdCharAttribute as CFString, &cmdCharRef) == .success,
           let cmdChar = cmdCharRef as? String,
           cmdChar.uppercased() == "C" {
            var modifiersRef: CFTypeRef?
            let modifiers: Int
            if AXUIElementCopyAttributeValue(element, kAXMenuItemCmdModifiersAttribute as CFString, &modifiersRef) == .success,
               let num = modifiersRef as? NSNumber {
                modifiers = num.intValue
            } else {
                modifiers = 0
            }
            // 0 = standard Command-only shortcut (⌘C)
            if modifiers == 0 {
                var enabledRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(element, kAXEnabledAttribute as CFString, &enabledRef) == .success,
                   let enabled = enabledRef as? Bool {
                    return enabled
                }
                return true
            }
        }

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return false
        }

        for child in children {
            if findEnabledCopyMenuItem(in: child, depth: depth + 1) {
                return true
            }
        }
        return false
    }

    private func convertAppKitPointToCG(_ appKitPoint: NSPoint) -> CGPoint {
        let primaryScreenHeight = NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 0
        return CGPoint(x: appKitPoint.x, y: primaryScreenHeight - appKitPoint.y)
    }

    // MARK: - Synthetic Copy & Pasteboard Snapshot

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
