// Sources/Wordsmith/Inference/MLXInferenceEngine.swift
import Foundation

final class MLXInferenceEngine: InferenceProvider {
    private let modelManager: ModelManager

    init(modelManager: ModelManager) {
        self.modelManager = modelManager
    }

    func transform(text: String, command: Command, context: InferenceContext?) async throws -> String {
        let prompts = Prompts.buildPrompt(for: command, text: text)
        return try await modelManager.generate(
            systemPrompt: prompts.system,
            userPrompt: prompts.user
        )
    }

    func isAvailable() async -> Bool {
        return await modelManager.isModelLoaded
    }
}
