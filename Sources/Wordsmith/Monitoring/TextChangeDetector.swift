// Sources/Wordsmith/Monitoring/TextChangeDetector.swift
import Foundation

/// Represents a detected text change.
struct TextChange {
    let previousText: String
    let fullText: String
}

/// Tracks the previous text snapshot and fires when meaningful change is detected.
final class TextChangeDetector {
    private var lastSnapshot: String?

    /// Returns a TextChange if the new text differs meaningfully from the last snapshot.
    func detectChange(newText: String) -> TextChange? {
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)

        // Skip empty text
        guard !trimmed.isEmpty else {
            lastSnapshot = nil
            return nil
        }

        // First snapshot — store and return nil (no change yet)
        guard let previous = lastSnapshot else {
            lastSnapshot = newText
            return nil
        }

        // No change
        guard newText != previous else {
            return nil
        }

        // Meaningful change detected
        lastSnapshot = newText
        return TextChange(previousText: previous, fullText: newText)
    }

    /// Reset the detector (e.g., when focused element changes).
    func reset() {
        lastSnapshot = nil
    }

    /// Set the snapshot without triggering a change (e.g., after accepting a suggestion).
    func setSnapshot(_ text: String) {
        lastSnapshot = text
    }
}
