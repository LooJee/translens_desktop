import AppKit
import Foundation

@MainActor
final class GlobalMouseSelectionMonitor {
    private let selectionReader: AccessibilitySelectionReader
    private var monitors: [Any] = []
    private var mouseDownPoint: NSPoint?
    private var checkTask: Task<Void, Never>?
    private var excludedBundleIDs: Set<String> = []
    private var isEnabled: Bool = false

    var onSelectionDetected: ((_ text: String, _ screenPoint: NSPoint) -> Void)?
    var onDismissRequested: (() -> Void)?

    init(selectionReader: AccessibilitySelectionReader) {
        self.selectionReader = selectionReader
    }

    func configure(enabled: Bool, excludedBundleIDs: [String]) {
        self.excludedBundleIDs = Set(excludedBundleIDs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
        if enabled != isEnabled {
            isEnabled = enabled
            if enabled {
                start()
            } else {
                stop()
            }
        }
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
            Task { @MainActor in
                self?.handleMouseUp(clickCount: clickCount)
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
        checkTask?.cancel()
        mouseDownPoint = NSEvent.mouseLocation
        onDismissRequested?()
    }

    private func handleMouseUp(clickCount: Int) {
        guard isEnabled else { return }
        if let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier {
            if frontmost == Bundle.main.bundleIdentifier || excludedBundleIDs.contains(frontmost) {
                return
            }
        }

        let upPoint = NSEvent.mouseLocation
        let draggedEnough: Bool
        if let down = mouseDownPoint {
            let dist = hypot(upPoint.x - down.x, upPoint.y - down.y)
            draggedEnough = dist >= 10
        } else {
            draggedEnough = false
        }
        mouseDownPoint = nil

        guard draggedEnough || clickCount >= 2 else { return }

        checkTask?.cancel()
        checkTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(75))
            guard !Task.isCancelled, let self else { return }
            guard let text = self.selectionReader.readSelectedTextAXOnly() else { return }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 2000 else { return }
            self.onSelectionDetected?(trimmed, NSEvent.mouseLocation)
        }
    }
}
