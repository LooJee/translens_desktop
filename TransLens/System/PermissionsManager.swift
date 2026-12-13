import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
final class PermissionsManager {
    private(set) var isAccessibilityGranted: Bool = false
    private(set) var isScreenRecordingGranted: Bool = false
    private var pollTimer: Timer?
    private var trustMonitorTimer: Timer?

    var onAccessibilityGranted: (() -> Void)?

    init() {
        refresh()
        if !isAccessibilityGranted {
            startTrustMonitor()
        }
    }

    func refresh() {
        let wasGranted = isAccessibilityGranted
        isAccessibilityGranted = AXIsProcessTrusted()
        isScreenRecordingGranted = CGPreflightScreenCaptureAccess()

        if !wasGranted && isAccessibilityGranted {
            stopTrustMonitor()
            onAccessibilityGranted?()
        }
    }

    func startPolling(interval: TimeInterval = 2.0) {
        stopPolling()
        refresh()
        pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func startTrustMonitor() {
        stopTrustMonitor()
        trustMonitorTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    private func stopTrustMonitor() {
        trustMonitorTimer?.invalidate()
        trustMonitorTimer = nil
    }

    @discardableResult
    func requestAccessibilityPrompt() -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        refresh()
        return trusted
    }

    @discardableResult
    func requestScreenRecordingPrompt() -> Bool {
        let granted = CGRequestScreenCaptureAccess()
        refresh()
        return granted
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
