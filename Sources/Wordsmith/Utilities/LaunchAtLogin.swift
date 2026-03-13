// Sources/Wordsmith/Utilities/LaunchAtLogin.swift
import ServiceManagement
import Combine

final class LaunchAtLogin: ObservableObject {
    @Published var isEnabled: Bool {
        didSet {
            if isEnabled {
                try? SMAppService.mainApp.register()
            } else {
                try? SMAppService.mainApp.unregister()
            }
        }
    }

    init() {
        self.isEnabled = (SMAppService.mainApp.status == .enabled)
    }
}
