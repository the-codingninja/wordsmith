// Sources/Wordsmith/Monitoring/RephraseService.swift
import Foundation

/// Result of a rephrase operation.
struct RephraseResult {
    let originalText: String
    let correctedText: String
    let command: Command
    let hasChanges: Bool
}

/// Wraps InferenceEngine to run the user's chosen default style on text.
actor RephraseService {

    private let inferenceEngine: InferenceProvider
    private var currentTask: Task<RephraseResult, Error>?

    /// Minimum interval between successive checks (seconds).
    private let rateLimitInterval: TimeInterval = 0.5

    /// Texts shorter than this are skipped.
    private let minimumTextLength = 10

    /// Texts longer than this are skipped.
    private let maximumTextLength = 5000

    private var lastCheckTime: Date?

    init(inferenceEngine: InferenceProvider) {
        self.inferenceEngine = inferenceEngine
    }

    /// Run the default rephrase command on the given text.
    func rephrase(text: String) async throws -> RephraseResult {
        // Cancel any in-flight task
        currentTask?.cancel()
        currentTask = nil

        // Length guard
        guard text.count >= minimumTextLength, text.count <= maximumTextLength else {
            return RephraseResult(
                originalText: text, correctedText: text,
                command: defaultCommand(), hasChanges: false
            )
        }

        // Rate limiting
        if let lastTime = lastCheckTime {
            let elapsed = Date().timeIntervalSince(lastTime)
            if elapsed < rateLimitInterval {
                let waitNs = UInt64((rateLimitInterval - elapsed) * 1_000_000_000)
                try await Task.sleep(nanoseconds: waitNs)
            }
        }

        let command = defaultCommand()

        let task = Task<RephraseResult, Error> {
            try Task.checkCancellation()

            let context = InferenceContext(appBundleId: nil, appName: nil)
            let correctedText = try await inferenceEngine.transform(
                text: text,
                command: command,
                context: context
            )

            try Task.checkCancellation()

            // Strip wrapping quotes the model may add
            let cleaned = Self.stripWrappingQuotes(correctedText)

            let hasChanges = cleaned != text
            return RephraseResult(
                originalText: text, correctedText: cleaned,
                command: command, hasChanges: hasChanges
            )
        }

        currentTask = task
        let result = try await task.value
        lastCheckTime = Date()
        return result
    }

    func cancel() {
        currentTask?.cancel()
        currentTask = nil
    }

    // MARK: - Helpers

    /// Read the user's default command from UserDefaults.
    private func defaultCommand() -> Command {
        let raw = UserDefaults.standard.string(forKey: "defaultCommand") ?? Command.fixGrammar.rawValue
        return Command(rawValue: raw) ?? .fixGrammar
    }

    /// Strip wrapping quotes that the LLM sometimes adds.
    private static func stripWrappingQuotes(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.hasPrefix("\"") && result.hasSuffix("\"") && result.count > 1 {
            result = String(result.dropFirst().dropLast())
        }
        if result.hasPrefix("'") && result.hasSuffix("'") && result.count > 1 {
            result = String(result.dropFirst().dropLast())
        }
        if result.hasPrefix("\u{201C}") && result.hasSuffix("\u{201D}") && result.count > 1 {
            result = String(result.dropFirst().dropLast())
        }
        return result
    }
}
