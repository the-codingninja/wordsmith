// Sources/Wordsmith/Inference/InferenceProtocol.swift
import Foundation

enum Command: String {
    case wordsmith = "wordsmith"

    var displayName: String {
        return "Wordsmith"
    }
}

struct InferenceContext {
    let appBundleId: String?
    let appName: String?
}

protocol InferenceProvider {
    func transform(text: String, command: Command, context: InferenceContext?) async throws -> String
    func isAvailable() async -> Bool
}
