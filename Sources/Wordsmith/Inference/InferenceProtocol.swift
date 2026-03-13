// Sources/Wordsmith/Inference/InferenceProtocol.swift
import Foundation

enum Command: String, CaseIterable {
    case fixGrammar = "fix_grammar"
    case professional = "professional"
    case casual = "casual"
    case shorten = "shorten"

    var displayName: String {
        switch self {
        case .fixGrammar: return "Default"
        case .professional: return "Professional"
        case .casual: return "Casual"
        case .shorten: return "Shorten"
        }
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
