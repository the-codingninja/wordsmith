// Sources/Wordsmith/UI/SettingsView.swift
import SwiftUI
import AppKit

// MARK: - Settings Window Controller

final class SettingsWindowController {
    private var window: NSWindow?
    private var windowDelegate: WindowCloseDelegate?

    @MainActor
    func show(
        launchAtLogin: LaunchAtLogin,
        modelManager: ModelManager
    ) {
        if let existingWindow = window {
            existingWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let settingsView = SettingsView(
            launchAtLogin: launchAtLogin,
            modelManager: modelManager
        )

        let hostingView = NSHostingView(rootView: settingsView)
        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 400),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        newWindow.title = "Wordsmith Settings"
        newWindow.contentView = hostingView
        newWindow.center()
        newWindow.isReleasedWhenClosed = false
        let closeDelegate = WindowCloseDelegate { [weak self] in
            self?.window = nil
            self?.windowDelegate = nil
        }
        self.windowDelegate = closeDelegate
        newWindow.delegate = closeDelegate
        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        self.window = newWindow
    }
}

// Helper to detect window close and nil out the reference
private final class WindowCloseDelegate: NSObject, NSWindowDelegate {
    let onClose: () -> Void
    init(onClose: @escaping () -> Void) {
        self.onClose = onClose
    }
    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}

// MARK: - Settings View

struct SettingsView: View {
    @ObservedObject var launchAtLogin: LaunchAtLogin
    @ObservedObject var modelManager: ModelManager

    var body: some View {
        TabView {
            GeneralTab(launchAtLogin: launchAtLogin)
                .tabItem { Label("General", systemImage: "gear") }

            ModelTab(modelManager: modelManager)
                .tabItem { Label("Model", systemImage: "cpu") }

            AboutTab()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 500, height: 400)
    }
}

// MARK: - General Tab

private struct GeneralTab: View {
    @ObservedObject var launchAtLogin: LaunchAtLogin
    @AppStorage("defaultCommand") private var defaultCommand: String = Command.fixGrammar.rawValue
    var body: some View {
        Form {
            Toggle("Launch at Login", isOn: $launchAtLogin.isEnabled)

            Picker("Default Command", selection: $defaultCommand) {
                ForEach(Command.allCases, id: \.rawValue) { command in
                    Text(command.displayName).tag(command.rawValue)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Model Tab

private struct ModelTab: View {
    @ObservedObject var modelManager: ModelManager

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Language Model")
                .font(.headline)

            HStack {
                Text("Status:")
                    .foregroundColor(.secondary)
                if modelManager.isModelLoaded {
                    Text("Loaded")
                        .foregroundColor(.green)
                } else if modelManager.isDownloading {
                    Text("Downloading (\(Int(modelManager.downloadProgress * 100))%)")
                        .foregroundColor(.orange)
                } else {
                    Text("Not loaded")
                        .foregroundColor(.red)
                }
            }

            HStack {
                Text("Model:")
                    .foregroundColor(.secondary)
                Text("SmolLM2-1.7B-Instruct (4-bit)")
            }

            HStack {
                Text("Size:")
                    .foregroundColor(.secondary)
                Text("~900 MB")
            }

            Button("Re-download Model") {
                Task {
                    try? await modelManager.loadModel()
                }
            }
            .disabled(modelManager.isDownloading)

            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - About Tab

private struct AboutTab: View {
    var body: some View {
        VStack(spacing: 12) {
            Spacer()

            Image(systemName: "textformat.abc")
                .font(.system(size: 48))
                .foregroundColor(.accentColor)

            Text("Wordsmith")
                .font(.largeTitle.bold())

            Text("Version 0.1.0")
                .foregroundColor(.secondary)

            Text("Local-first text correction for Mac")
                .font(.body)
                .foregroundColor(.secondary)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
