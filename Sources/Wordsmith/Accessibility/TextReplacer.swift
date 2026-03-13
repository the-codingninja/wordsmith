// Sources/Wordsmith/Accessibility/TextReplacer.swift
import AppKit
import ApplicationServices

enum ReplaceResult {
    case directReplace       // Replaced via accessibility API
    case clipboardFallback   // Pasted via Cmd+V
    case copiedToClipboard   // Could only copy — user must paste manually
    case failed(String)      // Nothing worked
}

final class TextReplacer {
    private let bridge: AccessibilityBridge
    private let clipboard: ClipboardManager

    init(bridge: AccessibilityBridge, clipboard: ClipboardManager) {
        self.bridge = bridge
        self.clipboard = clipboard
    }

    /// Replace selected text in the focused application.
    /// Tries: 1) AX API set, 2) Cmd+V paste, 3) copy to clipboard only.
    func replaceSelectedText(with newText: String) async -> ReplaceResult {
        // Try direct accessibility replace
        if tryAccessibilityReplace(newText) {
            return .directReplace
        }

        // Try simulated paste
        if await tryPasteReplace(newText) {
            return .clipboardFallback
        }

        // Last resort: just put it on clipboard
        clipboard.copyToClipboard(newText)
        return .copiedToClipboard
    }

    private func tryAccessibilityReplace(_ newText: String) -> Bool {
        guard let element = try? bridge.getFocusedElement() else { return false }

        // Try setting AXSelectedText directly
        if bridge.supportsAttribute(kAXSelectedTextAttribute as String, element: element) {
            do {
                try bridge.writeAttribute(kAXSelectedTextAttribute as String, value: newText, to: element)
                return true
            } catch {
                // Fall through to next method
            }
        }

        return false
    }

    private func tryPasteReplace(_ newText: String) async -> Bool {
        // Save clipboard, put our text on it, paste, restore
        clipboard.saveClipboard()
        clipboard.copyToClipboard(newText)

        // Simulate Cmd+V
        simulateKeyPress(keyCode: 9, flags: .maskCommand) // 9 = 'V' key

        // Brief delay for paste to complete
        try? await Task.sleep(nanoseconds: 150_000_000) // 150ms

        // Restore original clipboard
        clipboard.restoreClipboard()

        // We can't easily verify paste succeeded, assume it did
        return true
    }

    /// Replace the full text content of a specific AXUIElement.
    /// Unlike `replaceSelectedText`, this writes to kAXValueAttribute directly.
    /// Fallback: select all (Cmd+A), then paste via clipboard.
    func replaceFullText(with newText: String, in element: AXUIElement) async -> ReplaceResult {
        // Try writing kAXValueAttribute directly
        if bridge.supportsAttribute(kAXValueAttribute as String, element: element) {
            let result = AXUIElementSetAttributeValue(
                element,
                kAXValueAttribute as CFString,
                newText as CFTypeRef
            )
            if result == .success {
                return .directReplace
            }
        }

        // Fallback: select all text in the element, then replace via paste
        // First, try setting the selected text range to cover all text
        if let currentText = bridge.readValue(from: element) {
            var fullRange = CFRangeMake(0, currentText.utf16.count)
            if let rangeValue = AXValueCreate(.cfRange, &fullRange) {
                let setResult = AXUIElementSetAttributeValue(
                    element,
                    kAXSelectedTextRangeAttribute as CFString,
                    rangeValue
                )
                if setResult == .success {
                    // Now replace the selected text
                    let writeResult = AXUIElementSetAttributeValue(
                        element,
                        kAXSelectedTextAttribute as CFString,
                        newText as CFTypeRef
                    )
                    if writeResult == .success {
                        return .directReplace
                    }
                }
            }
        }

        // Last resort: Cmd+A to select all, then paste
        simulateKeyPress(keyCode: 0, flags: .maskCommand) // 0 = 'A' key (Select All)
        try? await Task.sleep(nanoseconds: 100_000_000) // 100ms

        return await tryPasteReplace(newText) ? .clipboardFallback : .copiedToClipboard
    }

    private func simulateKeyPress(keyCode: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        keyDown?.flags = flags
        keyDown?.post(tap: .cghidEventTap)

        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        keyUp?.flags = flags
        keyUp?.post(tap: .cghidEventTap)
    }
}
