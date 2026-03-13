// Sources/Wordsmith/UI/OnboardingWindow.swift
import SwiftUI
import AppKit

final class OnboardingWindowController {
    private var window: NSWindow?

    static let hasCompletedOnboardingKey = "hasCompletedOnboarding"

    static var hasCompletedOnboarding: Bool {
        UserDefaults.standard.bool(forKey: hasCompletedOnboardingKey)
    }

    func showIfNeeded(permissionManager: PermissionManager, modelManager: ModelManager) {
        guard !Self.hasCompletedOnboarding else { return }
        show(permissionManager: permissionManager, modelManager: modelManager)
    }

    func show(permissionManager: PermissionManager, modelManager: ModelManager) {
        let view = OnboardingView(
            permissionManager: permissionManager,
            modelManager: modelManager,
            onComplete: { [weak self] in
                UserDefaults.standard.set(true, forKey: Self.hasCompletedOnboardingKey)
                self?.window?.close()
                self?.window = nil
            }
        )

        let hostingView = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 480),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Welcome to Wordsmith"
        window.contentView = hostingView
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        self.window = window
    }
}

// MARK: - Onboarding View

struct OnboardingView: View {
    @ObservedObject var permissionManager: PermissionManager
    @ObservedObject var modelManager: ModelManager
    let onComplete: () -> Void

    @State private var currentStep = 0
    @State private var showLogs = false

    var body: some View {
        VStack(spacing: 0) {
            // Step content
            Group {
                switch currentStep {
                case 0:
                    welcomeStep
                case 1:
                    accessibilityStep
                case 2:
                    modelStep
                default:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            // Navigation bar
            HStack {
                // Step indicator
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { step in
                        Circle()
                            .fill(step == currentStep ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: 8, height: 8)
                    }
                }

                Spacer()

                if currentStep < 2 {
                    Button("Next") {
                        withAnimation {
                            currentStep += 1
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!canAdvance)
                } else {
                    Button("Get Started") {
                        onComplete()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!modelManager.isModelLoaded)
                }
            }
            .padding(20)
        }
        .frame(width: 480, height: 480)
    }

    private var canAdvance: Bool {
        switch currentStep {
        case 1:
            return permissionManager.isAccessibilityGranted
        case 2:
            return modelManager.isModelLoaded
        default:
            return true
        }
    }

    // MARK: - Step 1: Welcome

    private var welcomeStep: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "textformat.abc")
                .font(.system(size: 56))
                .foregroundColor(.accentColor)

            Text("Wordsmith")
                .font(.largeTitle.bold())

            Text("Rephrase and polish your writing\nright on your Mac.")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            Spacer()
        }
        .padding(24)
    }

    // MARK: - Step 2: Accessibility

    private var accessibilityStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Accessibility Permission")
                .font(.title2.bold())

            Text("Wordsmith needs accessibility access to read and replace selected text in other apps.")
                .font(.body)
                .foregroundColor(.secondary)

            Spacer()

            HStack(spacing: 12) {
                Image(systemName: permissionManager.isAccessibilityGranted ? "checkmark.circle.fill" : "xmark.circle")
                    .foregroundColor(permissionManager.isAccessibilityGranted ? .green : .red)
                    .font(.title2)

                VStack(alignment: .leading, spacing: 2) {
                    Text(permissionManager.isAccessibilityGranted ? "Permission Granted" : "Permission Required")
                        .font(.headline)
                    Text(permissionManager.isAccessibilityGranted
                         ? "Wordsmith can read and replace text."
                         : "Open System Settings to grant access.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                if !permissionManager.isAccessibilityGranted {
                    Button("Grant Access") {
                        permissionManager.requestAccessibility()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .background(Color.secondary.opacity(0.08))
            .cornerRadius(10)

            Spacer()
        }
        .padding(24)
    }

    // MARK: - Step 3: Model Download

    private var modelStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Downloading AI Model")
                .font(.title2.bold())

            Text("Wordsmith uses a local language model (~900 MB) for on-device text correction. No data leaves your Mac.")
                .font(.body)
                .foregroundColor(.secondary)

            // Status card
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    if modelManager.isModelLoaded {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                            .font(.title2)
                        Text("Model Ready")
                            .font(.headline)
                    } else if let error = modelManager.downloadError {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.red)
                            .font(.title2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Download Failed")
                                .font(.headline)
                                .foregroundColor(.red)
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                        }
                    } else if modelManager.isDownloading {
                        ProgressView()
                            .controlSize(.small)
                        Text("Downloading... \(Int(modelManager.downloadProgress * 100))%")
                            .font(.headline)
                    } else {
                        Image(systemName: "arrow.down.circle")
                            .foregroundColor(.secondary)
                            .font(.title2)
                        Text("Model Not Downloaded")
                            .font(.headline)
                    }
                    Spacer()
                }

                if modelManager.isDownloading {
                    ProgressView(value: modelManager.downloadProgress)
                        .progressViewStyle(.linear)
                }

                Text("SmolLM2-1.7B-Instruct (4-bit quantized, ~900MB)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding()
            .background(Color.secondary.opacity(0.08))
            .cornerRadius(10)

            // Action buttons
            HStack(spacing: 12) {
                if !modelManager.isModelLoaded && !modelManager.isDownloading {
                    Button(modelManager.downloadError != nil ? "Retry Download" : "Download Model") {
                        Task {
                            try? await modelManager.loadModel()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button(showLogs ? "Hide Logs" : "Show Logs") {
                    withAnimation { showLogs.toggle() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            // Log viewer
            if showLogs {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(modelManager.logMessages.enumerated()), id: \.offset) { index, msg in
                                Text(msg)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundColor(msg.contains("ERROR") ? .red : .secondary)
                                    .id(index)
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxHeight: 100)
                    .background(Color.black.opacity(0.05))
                    .cornerRadius(6)
                    .onChange(of: modelManager.logMessages.count) {
                        if let last = modelManager.logMessages.indices.last {
                            proxy.scrollTo(last, anchor: .bottom)
                        }
                    }
                }
            }

            Spacer()
        }
        .padding(24)
    }

}
