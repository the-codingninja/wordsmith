// Sources/Wordsmith/Inference/ModelManager.swift
import Foundation
import MLXLMCommon
import MLXLLM

enum ModelError: Error, LocalizedError {
    case notLoaded
    case generationFailed

    var errorDescription: String? {
        switch self {
        case .notLoaded: return "Model is not loaded"
        case .generationFailed: return "Model generation failed"
        }
    }
}

@MainActor
final class ModelManager: ObservableObject {
    @Published var isModelLoaded = false
    @Published var isDownloading = false
    @Published var downloadProgress: Double = 0
    @Published var logMessages: [String] = []
    @Published var downloadError: String?

    static let modelID = "Irfanuruchi/SmolLM2-1.7B-Instruct-MLX-4bit"

    private var modelContainer: ModelContainer?

    private func log(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let entry = "[\(timestamp)] \(message)"
        logMessages.append(entry)
        print("[Wordsmith] \(message)")
    }

    /// Check if model files are bundled inside the .app bundle.
    private func bundledModelDirectory() -> URL? {
        guard let resourceURL = Bundle.main.resourceURL else { return nil }
        let modelDir = resourceURL.appendingPathComponent("Models")
        let configFile = modelDir.appendingPathComponent("config.json")
        guard FileManager.default.fileExists(atPath: configFile.path) else { return nil }
        return modelDir
    }

    func loadModel() async throws {
        isDownloading = true
        downloadProgress = 0
        downloadError = nil

        do {
            let configuration: ModelConfiguration

            if let bundledDir = bundledModelDirectory() {
                log("Loading bundled model from \(bundledDir.lastPathComponent)")
                configuration = ModelConfiguration(directory: bundledDir)
            } else {
                log("Downloading model: \(Self.modelID)")
                configuration = ModelConfiguration(id: Self.modelID)
            }

            let container = try await LLMModelFactory.shared.loadContainer(
                configuration: configuration
            ) { [weak self] progress in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let prevMilestone = Int(self.downloadProgress * 10)
                    let pct = progress.fractionCompleted
                    self.downloadProgress = pct
                    let newMilestone = Int(pct * 10)
                    if newMilestone > prevMilestone {
                        self.log("Loading progress: \(Int(pct * 100))%")
                    }
                }
            }

            self.modelContainer = container
            isDownloading = false
            isModelLoaded = true
            log("Model loaded successfully!")
        } catch {
            isDownloading = false
            let errorMsg = error.localizedDescription
            downloadError = errorMsg
            log("ERROR: Model loading failed — \(errorMsg)")
            throw error
        }
    }

    func generate(systemPrompt: String, userPrompt: String) async throws -> String {
        guard let container = modelContainer else {
            throw ModelError.notLoaded
        }

        let session = ChatSession(
            container,
            instructions: systemPrompt,
            generateParameters: GenerateParameters(
                maxTokens: 2048,
                temperature: 0.1
            )
        )

        let response = try await session.respond(to: userPrompt)
        let trimmed = response.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmed.isEmpty else {
            throw ModelError.generationFailed
        }

        return trimmed
    }
}
