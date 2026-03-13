// Sources/Wordsmith/Core/PermissionManager.swift
import AppKit
import Combine

final class PermissionManager: ObservableObject {
    @Published private(set) var isAccessibilityGranted: Bool = false

    private var pollTimer: Timer?

    init() {
        checkAccessibility()
        startPolling()
    }

    func checkAccessibility() {
        isAccessibilityGranted = AXIsProcessTrusted()
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    private func startPolling() {
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.checkAccessibility()
        }
    }

    deinit {
        pollTimer?.invalidate()
    }
}
