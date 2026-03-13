// Sources/Wordsmith/UI/MenuBarView.swift
import AppKit

final class MenuBarView: NSObject {
    private let permissionManager: PermissionManager
    private let modelManager: ModelManager
    private let launchAtLogin: LaunchAtLogin

    var onOpenSettings: (() -> Void)?

    init(permissionManager: PermissionManager, modelManager: ModelManager, launchAtLogin: LaunchAtLogin) {
        self.permissionManager = permissionManager
        self.modelManager = modelManager
        self.launchAtLogin = launchAtLogin
    }

    @MainActor func buildMenu() -> NSMenu {
        let menu = NSMenu()

        let titleItem = NSMenuItem(title: "Wordsmith", action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)

        menu.addItem(NSMenuItem.separator())

        // Model status
        let modelStatus: String
        if modelManager.isModelLoaded {
            modelStatus = "\u{2713} Model: Ready"
        } else if modelManager.isDownloading {
            let pct = Int(modelManager.downloadProgress * 100)
            modelStatus = "\u{21BB} Model: Downloading (\(pct)%)"
        } else {
            modelStatus = "\u{2717} Model: Not Loaded"
        }
        let modelItem = NSMenuItem(title: modelStatus, action: nil, keyEquivalent: "")
        modelItem.isEnabled = false
        menu.addItem(modelItem)

        // Accessibility status
        let accessibilityStatus: String
        if permissionManager.isAccessibilityGranted {
            accessibilityStatus = "\u{2713} Accessibility: Granted"
        } else {
            accessibilityStatus = "\u{2717} Accessibility: Not Granted"
        }
        let accessItem = NSMenuItem(title: accessibilityStatus, action: nil, keyEquivalent: "")
        if !permissionManager.isAccessibilityGranted {
            accessItem.action = #selector(AppDelegate.openAccessibilitySettings)
            accessItem.target = NSApp.delegate
        } else {
            accessItem.isEnabled = false
        }
        menu.addItem(accessItem)

        menu.addItem(NSMenuItem.separator())

        // Default Style submenu
        let styleMenu = NSMenu()
        let currentDefault = UserDefaults.standard.string(forKey: "defaultCommand") ?? Command.fixGrammar.rawValue
        for command in Command.allCases {
            let item = NSMenuItem(
                title: command.displayName,
                action: #selector(changeDefaultStyle(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = command.rawValue
            item.state = command.rawValue == currentDefault ? .on : .off
            styleMenu.addItem(item)
        }
        let styleItem = NSMenuItem(title: "Default Style", action: nil, keyEquivalent: "")
        styleItem.submenu = styleMenu
        menu.addItem(styleItem)

        // Launch at Login toggle
        let launchItem = NSMenuItem(title: "Launch at Login", action: #selector(AppDelegate.toggleLaunchAtLogin), keyEquivalent: "")
        launchItem.state = launchAtLogin.isEnabled ? .on : .off
        launchItem.target = NSApp.delegate
        menu.addItem(launchItem)

        // Settings
        let settingsItem = NSMenuItem(title: "Settings...", action: #selector(openSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(NSMenuItem.separator())

        menu.addItem(NSMenuItem(title: "Quit Wordsmith", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        return menu
    }

    @objc private func changeDefaultStyle(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String else { return }
        UserDefaults.standard.set(rawValue, forKey: "defaultCommand")
        if let appDelegate = NSApp.delegate as? AppDelegate {
            Task { @MainActor in
                appDelegate.statusItem?.menu = self.buildMenu()
            }
        }
    }

    @objc private func openSettings() {
        onOpenSettings?()
    }
}
