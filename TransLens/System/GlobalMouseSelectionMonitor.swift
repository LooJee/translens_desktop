import AppKit
import Foundation

@MainActor
final class GlobalMouseSelectionMonitor {
    private let selectionReader: AccessibilitySelectionReader
    private var monitors: [Any] = []
    private var mouseDownPoint: NSPoint?
    private var mouseDownPID: pid_t?
    private var mouseDownWindowFrame: CGRect?
    private var mouseDownOnNonTextControl = false
    private var checkTask: Task<Void, Never>?
    private var excludedBundleIDs: Set<String> = []
    private var isEnabled: Bool = false

    var shouldIgnoreMouseDown: ((_ screenPoint: NSPoint) -> Bool)?
    var onSelectionDetected: ((_ text: String, _ screenPoint: NSPoint) -> Void)?
    var onDismissRequested: (() -> Void)?

    init(selectionReader: AccessibilitySelectionReader) {
        self.selectionReader = selectionReader
    }

    static func shouldCheckSelection(dragDistance: CGFloat, clickCount: Int, shiftHeld: Bool) -> Bool {
        dragDistance >= 5 || clickCount >= 2 || shiftHeld
    }

    func configure(enabled: Bool, excludedBundleIDs: [String]) {
        self.excludedBundleIDs = Set(
            excludedBundleIDs
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        if enabled != isEnabled {
            isEnabled = enabled
            if enabled {
                start()
            } else {
                stop()
            }
        }
    }

    func restart() {
        guard isEnabled else { return }
        start()
    }

    func stop() {
        checkTask?.cancel()
        checkTask = nil
        for monitor in monitors {
            NSEvent.removeMonitor(monitor)
        }
        monitors.removeAll()
    }

    private func start() {
        stop()

        if let downMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            Task { @MainActor in
                self?.handleMouseDown()
            }
        }) {
            monitors.append(downMonitor)
        }

        if let upMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { [weak self] event in
            let clickCount = event.clickCount
            let shiftHeld = event.modifierFlags.contains(.shift)
            Task { @MainActor in
                self?.handleMouseUp(clickCount: clickCount, shiftHeld: shiftHeld)
            }
        }) {
            monitors.append(upMonitor)
        }

        if let scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] _ in
            Task { @MainActor in
                self?.checkTask?.cancel()
                self?.onDismissRequested?()
            }
        }) {
            monitors.append(scrollMonitor)
        }
    }

    private func handleMouseDown() {
        let point = NSEvent.mouseLocation
        if shouldIgnoreMouseDown?(point) == true {
            return
        }

        checkTask?.cancel()
        mouseDownPoint = point
        if let app = NSWorkspace.shared.frontmostApplication {
            let pid = app.processIdentifier
            mouseDownPID = pid
            mouseDownWindowFrame = selectionReader.focusedWindowFrame(for: pid)
            mouseDownOnNonTextControl = selectionReader.isNonTextControlAt(screenPoint: point, pid: pid)
        } else {
            mouseDownPID = nil
            mouseDownWindowFrame = nil
            mouseDownOnNonTextControl = false
        }

        onDismissRequested?()
    }

    private func handleMouseUp(clickCount: Int, shiftHeld: Bool) {
        guard isEnabled else { return }
        let upPoint = NSEvent.mouseLocation

        if shouldIgnoreMouseDown?(upPoint) == true {
            mouseDownPoint = nil
            return
        }

        if let app = NSWorkspace.shared.frontmostApplication {
            let bundleId = app.bundleIdentifier ?? ""
            if bundleId == Bundle.main.bundleIdentifier || excludedBundleIDs.contains(bundleId) {
                mouseDownPoint = nil
                return
            }

            if mouseDownOnNonTextControl {
                mouseDownPoint = nil
                return
            }

            if let downPID = mouseDownPID, downPID == app.processIdentifier,
               let downFrame = mouseDownWindowFrame,
               let upFrame = selectionReader.focusedWindowFrame(for: downPID),
               downFrame != upFrame {
                mouseDownPoint = nil
                return
            }
        }

        let dragDistance: CGFloat
        if let down = mouseDownPoint {
            dragDistance = hypot(upPoint.x - down.x, upPoint.y - down.y)
        } else {
            dragDistance = 0
        }
        mouseDownPoint = nil
        mouseDownPID = nil
        mouseDownWindowFrame = nil
        mouseDownOnNonTextControl = false

        guard Self.shouldCheckSelection(dragDistance: dragDistance, clickCount: clickCount, shiftHeld: shiftHeld) else {
            return
        }

        checkTask?.cancel()
        checkTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled, let self else { return }
            guard let text = await self.selectionReader.readSelectedTextForHover(
                at: upPoint,
                allowClipboardFallback: true
            ) else {
                return
            }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 2000 else { return }
            self.onSelectionDetected?(trimmed, upPoint)
        }
    }
}
