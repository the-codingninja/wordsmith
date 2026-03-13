// Sources/Wordsmith/App/AppDelegate.swift
import AppKit
import Combine
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem?
    private var menuBarView: MenuBarView?
    private var cancellables = Set<AnyCancellable>()

    // Services
    var permissionManager: PermissionManager!
    var modelManager: ModelManager!
    var inferenceEngine: MLXInferenceEngine!
    var clipboardManager: ClipboardManager!
    var bridge: AccessibilityBridge!
    var textReplacer: TextReplacer!
    var realtimeCoordinator: RealtimeCoordinator?
    private var launchAtLogin = LaunchAtLogin()
    private var onboarding: OnboardingWindowController?
    private var settingsWindowController: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        // Initialize core services
        permissionManager = PermissionManager()
        modelManager = ModelManager()
        inferenceEngine = MLXInferenceEngine(modelManager: modelManager)
        clipboardManager = ClipboardManager()

        // Initialize accessibility and text handling
        bridge = AccessibilityBridge()
        textReplacer = TextReplacer(bridge: bridge, clipboard: clipboardManager)

        // Initialize real-time coordinator
        realtimeCoordinator = RealtimeCoordinator(
            bridge: bridge,
            inferenceEngine: inferenceEngine,
            textReplacer: textReplacer
        )

        // Wire status indicator
        realtimeCoordinator?.onStatusChange = { [weak self] status in
            self?.updateStatusIcon(status)
        }

        // Initialize settings
        settingsWindowController = SettingsWindowController()

        // Initialize menu bar view
        menuBarView = MenuBarView(
            permissionManager: permissionManager,
            modelManager: modelManager,
            launchAtLogin: launchAtLogin
        )
        menuBarView?.onOpenSettings = { [weak self] in
            self?.openSettings()
        }

        // Set up menu bar
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "textformat.abc", accessibilityDescription: "Wordsmith")
        }

        rebuildMenu()

        // Rebuild menu when status changes
        permissionManager.$isAccessibilityGranted
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        modelManager.$isModelLoaded
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        // Auto-start real-time monitoring when model loads
        modelManager.$isModelLoaded
            .receive(on: RunLoop.main)
            .sink { [weak self] isLoaded in
                guard let self, isLoaded else { return }
                if self.permissionManager.isAccessibilityGranted {
                    self.realtimeCoordinator?.start()
                }
            }
            .store(in: &cancellables)

        modelManager.$isDownloading
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        modelManager.$downloadProgress
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        // Show onboarding if model not loaded (regardless of previous completion)
        onboarding = OnboardingWindowController()
        if !modelManager.isModelLoaded {
            // Reset onboarding flag so it shows the model download step
            UserDefaults.standard.set(false, forKey: OnboardingWindowController.hasCompletedOnboardingKey)
            onboarding?.show(permissionManager: permissionManager, modelManager: modelManager)
        }

        // Start model loading async on launch
        Task {
            do {
                print("[Wordsmith] Loading model: \(ModelManager.modelID)...")
                try await modelManager.loadModel()
                print("[Wordsmith] Model loaded successfully!")
            } catch {
                print("[Wordsmith] Model loading failed: \(error)")
                // Show onboarding so user can retry
                await MainActor.run {
                    self.onboarding?.show(permissionManager: self.permissionManager, modelManager: self.modelManager)
                }
            }
        }
    }

    @MainActor private func rebuildMenu() {
        statusItem?.menu = menuBarView?.buildMenu()
    }

    @objc func openAccessibilitySettings() {
        permissionManager.openAccessibilitySettings()
    }

    @MainActor @objc func toggleLaunchAtLogin() {
        launchAtLogin.isEnabled.toggle()
        rebuildMenu()
    }

    @MainActor private func updateStatusIcon(_ status: MonitoringStatus) {
        guard let button = statusItem?.button else { return }

        let symbolName: String
        let accessibilityLabel: String
        var symbolConfig: NSImage.SymbolConfiguration?

        switch status {
        case .off:
            symbolName = "textformat.abc"
            accessibilityLabel = "Wordsmith — Off"
            // Gray tint for off state
            symbolConfig = NSImage.SymbolConfiguration(paletteColors: [.tertiaryLabelColor])
        case .idle:
            symbolName = "textformat.abc"
            accessibilityLabel = "Wordsmith — Watching"
            symbolConfig = nil // Default template
        case .processing:
            symbolName = "ellipsis.circle"
            accessibilityLabel = "Wordsmith — Processing"
            symbolConfig = nil
        case .hasFixes:
            symbolName = "textformat.abc"
            accessibilityLabel = "Wordsmith — Suggestions available"
            symbolConfig = NSImage.SymbolConfiguration(paletteColors: [.systemGreen])
        case .noIssues:
            symbolName = "checkmark.circle"
            accessibilityLabel = "Wordsmith — Looks good"
            symbolConfig = NSImage.SymbolConfiguration(paletteColors: [.systemGreen])
        }

        var image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityLabel)
        if let config = symbolConfig {
            image = image?.withSymbolConfiguration(config)
        }
        // For default template rendering (idle state), keep template mode
        if symbolConfig == nil {
            image?.isTemplate = true
        }
        button.image = image
    }

    @MainActor @objc func openSettings() {
        settingsWindowController?.show(
            launchAtLogin: launchAtLogin,
            modelManager: modelManager
        )
    }

}
