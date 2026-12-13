import AppKit
import SwiftUI

final class KeyableFloatingPanel: NSPanel {
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            onEscapePressed?()
            return
        }
        super.keyDown(with: event)
    }
}

@MainActor
final class FloatingPanelController: NSObject, NSWindowDelegate {
    private var panel: KeyableFloatingPanel?
    private var globalClickMonitor: Any?
    private let defaultWidth: CGFloat = 416
    private let defaultHeight: CGFloat = 380

    var isPinnedProvider: (() -> Bool)?
    var onClose: (() -> Void)?

    func show<Content: View>(
        rootView: Content,
        near screenPoint: NSPoint? = nil,
        activate: Bool = true
    ) {
        let panel = ensurePanel()
        let hosting = NSHostingView(rootView: rootView)
        hosting.translatesAutoresizingMaskIntoConstraints = true
        hosting.autoresizingMask = [.width, .height]

        if let container = panel.contentView {
            container.subviews.forEach { $0.removeFromSuperview() }
            hosting.frame = container.bounds
            container.addSubview(hosting)
        }

        if !panel.isVisible {
            let targetSize = NSSize(
                width: max(380, panel.frame.width > 100 ? panel.frame.width : defaultWidth),
                height: max(280, panel.frame.height > 100 ? panel.frame.height : defaultHeight)
            )
            let frame = computeFrame(size: targetSize, near: screenPoint)
            panel.setFrame(frame, display: true)
        } else if let screenPoint, !(isPinnedProvider?() ?? false) {
            let frame = computeFrame(size: panel.frame.size, near: screenPoint)
            panel.setFrame(frame, display: true)
        }

        if activate {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }

        installOutsideClickMonitor()
    }

    func hide() {
        removeOutsideClickMonitor()
        panel?.orderOut(nil)
        onClose?()
    }

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    private func ensurePanel() -> KeyableFloatingPanel {
        if let panel { return panel }

        let initialRect = NSRect(x: 0, y: 0, width: defaultWidth, height: defaultHeight)
        let p = KeyableFloatingPanel(
            contentRect: initialRect,
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView, .resizable],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.titlebarAppearsTransparent = true
        p.titleVisibility = .hidden
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.minSize = NSSize(width: 340, height: 240)
        p.maxSize = NSSize(width: 680, height: 780)
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.standardWindowButton(.closeButton)?.isHidden = true
        p.standardWindowButton(.miniaturizeButton)?.isHidden = true
        p.standardWindowButton(.zoomButton)?.isHidden = true

        let effect = NSVisualEffectView(frame: initialRect)
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        effect.layer?.masksToBounds = true
        p.contentView = effect

        p.delegate = self
        p.onEscapePressed = { [weak self] in
            self?.hide()
        }

        panel = p
        return p
    }

    func windowDidResignKey(_ notification: Notification) {
        if !(isPinnedProvider?() ?? false) {
            hide()
        }
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if !(self.isPinnedProvider?() ?? false), self.isVisible {
                    self.hide()
                }
            }
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }

    private func computeFrame(size: NSSize, near point: NSPoint?) -> NSRect {
        let screen: NSScreen?
        if let point {
            screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) ?? NSScreen.main
        } else {
            screen = NSScreen.main ?? NSScreen.screens.first
        }

        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        let originX: CGFloat
        let originY: CGFloat

        if let point {
            originX = max(visible.minX + 12, min(visible.maxX - size.width - 12, point.x - size.width / 2))
            let belowY = point.y - size.height - 14
            if belowY >= visible.minY + 12 {
                originY = belowY
            } else {
                let aboveY = point.y + 18
                originY = min(visible.maxY - size.height - 12, max(visible.minY + 12, aboveY))
            }
        } else {
            // Centered in upper third for manual input / OCR
            originX = visible.midX - size.width / 2
            originY = visible.minY + visible.height * 0.56 - size.height / 2
        }

        let clampedY = max(visible.minY + 12, min(visible.maxY - size.height - 12, originY))
        return NSRect(x: originX, y: clampedY, width: size.width, height: size.height)
    }
}
