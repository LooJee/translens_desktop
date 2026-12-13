import AppKit
import SwiftUI

private final class NonActivatingTriggerPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

private struct HoverTriggerButtonView: View {
    let onTap: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onTap) {
            Text("译")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isHovered ? Color(red: 0.11, green: 0.31, blue: 0.85) : Color(red: 0.06, green: 0.09, blue: 0.16))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.25), radius: 5, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .frame(width: 40, height: 40)
        .onHover { hovering in
            isHovered = hovering
        }
        .help("译境划词翻译")
    }
}

@MainActor
final class HoverTriggerController {
    private var panel: NonActivatingTriggerPanel?
    private var autoDismissTask: Task<Void, Never>?
    private var pendingText: String = ""
    private var pendingPoint: NSPoint = .zero
    private var onTrigger: ((_ text: String, _ point: NSPoint) -> Void)?

    func contains(screenPoint: NSPoint) -> Bool {
        guard let panel, panel.isVisible else { return false }
        return panel.frame.insetBy(dx: -4, dy: -4).contains(screenPoint)
    }

    func show(text: String, near screenPoint: NSPoint, onTrigger: @escaping (_ text: String, _ point: NSPoint) -> Void) {
        self.pendingText = text
        self.pendingPoint = screenPoint
        self.onTrigger = onTrigger

        let panel = ensurePanel()
        let hosting = FirstMouseHostingView(rootView: HoverTriggerButtonView { [weak self] in
            guard let self else { return }
            let capturedText = self.pendingText
            let capturedPoint = self.pendingPoint
            self.hide()
            self.onTrigger?(capturedText, capturedPoint)
        })
        hosting.frame = NSRect(x: 0, y: 0, width: 40, height: 40)
        panel.contentView = hosting

        let frame = clampedFrame(near: screenPoint, size: NSSize(width: 40, height: 40))
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()

        autoDismissTask?.cancel()
        autoDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func hide() {
        autoDismissTask?.cancel()
        autoDismissTask = nil
        panel?.orderOut(nil)
    }

    private func ensurePanel() -> NonActivatingTriggerPanel {
        if let panel { return panel }
        let p = NonActivatingTriggerPanel(
            contentRect: NSRect(x: 0, y: 0, width: 40, height: 40),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .statusBar
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel = p
        return p
    }

    private func clampedFrame(near point: NSPoint, size: NSSize) -> NSRect {
        let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        var x = point.x + 8
        if x + size.width > visible.maxX - 8 {
            x = point.x - size.width - 8
        }
        x = max(visible.minX + 8, min(visible.maxX - size.width - 8, x))

        var y = point.y - size.height - 8
        if y < visible.minY + 8 {
            y = point.y + 8
        }
        y = max(visible.minY + 8, min(visible.maxY - size.height - 8, y))

        return NSRect(origin: NSPoint(x: x, y: y), size: size)
    }
}
