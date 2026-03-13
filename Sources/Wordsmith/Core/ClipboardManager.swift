// Sources/Wordsmith/Core/ClipboardManager.swift
import AppKit

final class ClipboardManager {
    private var savedContents: [NSPasteboard.PasteboardType: Data] = [:]
    private let pasteboard = NSPasteboard.general

    /// Save current clipboard contents so we can restore later
    func saveClipboard() {
        savedContents.removeAll()
        guard let types = pasteboard.types else { return }
        for type in types {
            if let data = pasteboard.data(forType: type) {
                savedContents[type] = data
            }
        }
    }

    /// Restore previously saved clipboard contents
    func restoreClipboard() {
        guard !savedContents.isEmpty else { return }
        pasteboard.clearContents()
        for (type, data) in savedContents {
            pasteboard.setData(data, forType: type)
        }
        savedContents.removeAll()
    }

    /// Copy text to clipboard
    func copyToClipboard(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// Read string from clipboard
    func readClipboard() -> String? {
        return pasteboard.string(forType: .string)
    }
}
