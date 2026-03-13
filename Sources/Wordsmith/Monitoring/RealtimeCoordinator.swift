// Sources/Wordsmith/Monitoring/RealtimeCoordinator.swift
import AppKit
import os.log

/// Status of the real-time monitoring pipeline.
enum MonitoringStatus {
    case off           // Not running
    case idle          // Running, watching for text
    case processing    // Inference in progress
    case hasFixes      // Suggestions available
    case noIssues      // Text checked, nothing to fix
}

/// Central orchestrator: TextMonitor → RephraseService → SuggestionCard → TextReplacer.
/// Always on — starts when model loads, runs until app quits.
@MainActor
final class RealtimeCoordinator {

    // MARK: - Dependencies

    private let bridge: AccessibilityBridge
    private let inferenceEngine: MLXInferenceEngine
    private let textReplacer: TextReplacer

    // MARK: - Status

    /// Callback fired whenever monitoring status changes.
    var onStatusChange: ((MonitoringStatus) -> Void)?

    private(set) var status: MonitoringStatus = .off {
        didSet {
            if status != oldValue {
                onStatusChange?(status)
                StatusBubble.shared.update(status: status, near: elementBottomRight())
            }
        }
    }

    // MARK: - Sub-components

    private var textMonitor: TextMonitor?
    private var rephraseService: RephraseService?

    // MARK: - State

    private(set) var isRunning = false
    private var lastCheckedElement: AXUIElement?
    private var checkTask: Task<Void, Never>?
    private var lastChangeTime = Date()
    private var isIdleMode = false
    private var powerCheckTimer: Timer?
    private var positionTimer: Timer?
    private var consecutiveSlowInferences = 0

    // Sentence-level correction state
    private var pendingCorrections: [SentenceCorrection] = []
    private var currentCorrectionIndex = 0
    private var currentFullText: String = ""
    private var lastElementFrame: NSRect?

    // MARK: - Constants

    private static let defaultPollInterval: TimeInterval = 0.3
    private static let idlePollInterval: TimeInterval = 10.0
    private static let lowPowerPollInterval: TimeInterval = 3.0
    private static let idleThreshold: TimeInterval = 120
    private static let slowInferenceThreshold: TimeInterval = 5.0
    private static let maxConsecutiveSlow = 3

    private let logger = Logger(subsystem: "com.wordsmith.app", category: "RealtimeCoordinator")

    // MARK: - Init

    init(bridge: AccessibilityBridge, inferenceEngine: MLXInferenceEngine, textReplacer: TextReplacer) {
        self.bridge = bridge
        self.inferenceEngine = inferenceEngine
        self.textReplacer = textReplacer
    }

    // MARK: - Lifecycle

    func start() {
        guard !isRunning else { return }
        stop()

        DebugLog.log("[RealtimeCoordinator] Starting...")

        let monitor = TextMonitor(bridge: bridge)
        let service = RephraseService(inferenceEngine: inferenceEngine)

        self.textMonitor = monitor
        self.rephraseService = service
        self.isRunning = true

        // Wire TextMonitor.onChange → rephrase
        monitor.onChange = { [weak self] textChange in
            self?.handleTextChange(textChange)
        }

        // Wire element change → dismiss suggestion
        monitor.onElementChanged = { [weak self] in
            self?.handleElementChanged()
        }

        monitor.start()
        startPowerMonitoring()

        // Observe app switches
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeAppDidChange(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )

        status = .idle
        logger.info("[RealtimeCoordinator] Started")
    }

    func stop() {
        textMonitor?.stop()
        textMonitor = nil
        rephraseService = nil
        checkTask?.cancel()
        checkTask = nil
        lastCheckedElement = nil
        isRunning = false
        status = .off
        stopPositionTracking()
        stopPowerMonitoring()
        lastElementFrame = nil
        SuggestionCard.shared.dismiss()

        NSWorkspace.shared.notificationCenter.removeObserver(
            self,
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )

        logger.info("[RealtimeCoordinator] Stopped")
    }

    // MARK: - Text Change Handling

    private func handleTextChange(_ textChange: TextChange) {
        DebugLog.log("[RealtimeCoordinator] Text change, \(textChange.fullText.count) chars")
        lastChangeTime = Date()

        // Dismiss any active corrections when text changes
        if !pendingCorrections.isEmpty {
            DebugLog.log("[RealtimeCoordinator] Text changed while showing corrections, dismissing")
            stopPositionTracking()
            pendingCorrections = []
            currentCorrectionIndex = 0
            lastElementFrame = nil
            SuggestionCard.shared.dismiss()
        }

        // Exit idle mode on text change
        if isIdleMode {
            isIdleMode = false
            textMonitor?.pollInterval = RealtimeCoordinator.defaultPollInterval
        }

        // Cancel any in-flight check
        checkTask?.cancel()

        checkTask = Task { [weak self] in
            guard let self else { return }

            // Power guardrail: low power mode
            self.adjustForPowerState()

            let startTime = Date()

            do {
                guard let service = self.rephraseService else { return }
                DebugLog.log("[RealtimeCoordinator] Starting rephrase...")
                await MainActor.run { self.status = .processing }

                let result = try await service.rephrase(text: textChange.fullText)

                guard !Task.isCancelled else { return }

                let elapsed = Date().timeIntervalSince(startTime)
                DebugLog.log("[RealtimeCoordinator] Rephrase done in \(String(format: "%.1f", elapsed))s, hasChanges=\(result.hasChanges)")
                self.trackInferenceLatency(elapsed)

                // Stale check: re-read element text — only discard if substantially different
                if let element = try? self.bridge.getFocusedElement() {
                    let currentText = self.bridge.readValue(from: element) ?? ""
                    let originalLen = result.originalText.count
                    let currentLen = currentText.count
                    let lenDiff = abs(currentLen - originalLen)

                    // Discard if text changed by more than 20% or 50 chars
                    if lenDiff > max(originalLen / 5, 50) || !currentText.contains(result.originalText.prefix(min(originalLen, 30))) {
                        DebugLog.log("[RealtimeCoordinator] Discarding stale result (len diff: \(lenDiff))")
                        return
                    }
                    self.lastCheckedElement = element
                }

                guard result.hasChanges else {
                    await MainActor.run { self.status = .noIssues }
                    // Reset to idle after 3 seconds
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    guard !Task.isCancelled else { return }
                    await MainActor.run { if self.status == .noIssues { self.status = .idle } }
                    return
                }

                // Show suggestion
                await MainActor.run {
                    self.showSuggestion(result)
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run { self.status = .idle }
                DebugLog.log("[RealtimeCoordinator] Rephrase failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Sentence-Level Corrections

    /// A single sentence/phrase correction.
    struct SentenceCorrection {
        let original: String
        let corrected: String
    }

    /// Split original and corrected text into sentences, find which ones changed.
    /// Uses best-match alignment instead of index-based to handle whitespace/formatting changes.
    private func buildSentenceCorrections(original: String, corrected: String) -> [SentenceCorrection] {
        // Normalize whitespace for comparison
        let normOrig = normalizeWhitespace(original)
        let normCorr = normalizeWhitespace(corrected)

        // If normalized texts are identical, no real changes
        guard normOrig != normCorr else {
            DebugLog.log("[RealtimeCoordinator] Texts identical after normalization, skipping")
            return []
        }

        let origSentences = splitSentences(normOrig)
        let corrSentences = splitSentences(normCorr)

        var corrections: [SentenceCorrection] = []
        var usedCorrIndices = Set<Int>()

        for orig in origSentences {
            let origTrimmed = orig.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !origTrimmed.isEmpty else { continue }

            // Find best matching corrected sentence
            var bestMatch: (index: Int, score: Double, text: String)?
            for (j, corr) in corrSentences.enumerated() {
                guard !usedCorrIndices.contains(j) else { continue }
                let corrTrimmed = corr.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !corrTrimmed.isEmpty else { continue }

                let score = wordOverlap(origTrimmed, corrTrimmed)
                if let current = bestMatch {
                    if score > current.score {
                        bestMatch = (j, score, corrTrimmed)
                    }
                } else if score > 0.3 {
                    bestMatch = (j, score, corrTrimmed)
                }
            }

            guard let match = bestMatch else { continue }
            usedCorrIndices.insert(match.index)

            // Skip if identical
            guard origTrimmed != match.text else { continue }

            // Check similarity
            guard isSimilarEnough(original: origTrimmed, corrected: match.text) else {
                DebugLog.log("[RealtimeCoordinator] Rejected over-edit: \"\(origTrimmed.prefix(30))...\"")
                continue
            }

            // Use the original (un-normalized) sentence for replacement
            // Find the original sentence in the raw text
            corrections.append(SentenceCorrection(original: origTrimmed, corrected: match.text))
        }
        return corrections
    }

    /// Normalize whitespace: collapse runs of whitespace/newlines to single space.
    private func normalizeWhitespace(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Word overlap score between two strings (0.0 to 1.0).
    private func wordOverlap(_ a: String, _ b: String) -> Double {
        let aWords = Set(a.lowercased().split(separator: " ").map(String.init))
        let bWords = Set(b.lowercased().split(separator: " ").map(String.init))
        let intersection = aWords.intersection(bWords).count
        let union = aWords.union(bWords).count
        return union > 0 ? Double(intersection) / Double(union) : 0
    }

    /// Check if a correction is similar enough to be a genuine fix, not a rewrite.
    private func isSimilarEnough(original: String, corrected: String) -> Bool {
        let origWords = Set(original.lowercased().split(separator: " ").map(String.init))
        let corrWords = Set(corrected.lowercased().split(separator: " ").map(String.init))

        // What fraction of original words are preserved?
        let preserved = origWords.intersection(corrWords).count
        let total = max(origWords.count, 1)
        let similarity = Double(preserved) / Double(total)

        // Length ratio
        let lenRatio = Double(corrected.count) / Double(max(original.count, 1))

        // New words added
        let addedWords = corrWords.subtracting(origWords)
        let addedRatio = Double(addedWords.count) / Double(total)

        // Reject if less than 40% of words are preserved
        if similarity < 0.4 {
            return false
        }

        // Reject if length changed more than 60%
        if lenRatio < 0.4 || lenRatio > 1.6 {
            return false
        }

        // Reject if more than half the words are new (hallucination check)
        if addedRatio > 0.5 {
            return false
        }

        return true
    }

    /// Split text into sentences using Foundation's linguistic tagger.
    private func splitSentences(_ text: String) -> [String] {
        var sentences: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { substring, _, _, _ in
            if let s = substring {
                sentences.append(s)
            }
        }
        // If no sentences found (short text), treat entire text as one sentence
        if sentences.isEmpty && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sentences.append(text)
        }
        return sentences
    }

    // MARK: - Show Suggestion (sentence by sentence)

    private func showSuggestion(_ result: RephraseResult) {
        let corrections = buildSentenceCorrections(
            original: result.originalText,
            corrected: result.correctedText
        )

        guard !corrections.isEmpty else {
            DebugLog.log("[RealtimeCoordinator] No corrections passed filter")
            status = .noIssues
            return
        }

        pendingCorrections = corrections
        currentCorrectionIndex = 0
        currentFullText = result.originalText
        status = .hasFixes

        DebugLog.log("[RealtimeCoordinator] \(corrections.count) correction(s) found")

        startPositionTracking()
        showCurrentCorrection(commandName: result.command.displayName)
    }

    private func showCurrentCorrection(commandName: String) {
        guard currentCorrectionIndex < pendingCorrections.count else {
            // All done
            finishCorrections()
            return
        }

        let correction = pendingCorrections[currentCorrectionIndex]
        let remaining = pendingCorrections.count - currentCorrectionIndex
        let label = remaining > 1 ? "\(commandName) (\(currentCorrectionIndex + 1)/\(pendingCorrections.count))" : commandName

        let card = SuggestionCard.shared

        card.onAccept = { [weak self] _ in
            guard let self else { return }
            // Replace this sentence in the full text — try exact match first, then normalized search
            if let range = self.currentFullText.range(of: correction.original) {
                self.currentFullText = self.currentFullText.replacingCharacters(in: range, with: correction.corrected)
            } else if let range = self.findNormalizedRange(of: correction.original, in: self.currentFullText) {
                self.currentFullText = self.currentFullText.replacingCharacters(in: range, with: correction.corrected)
            }
            // Write updated full text to element
            Task { @MainActor in
                if let element = self.lastCheckedElement {
                    let _ = await self.textReplacer.replaceFullText(with: self.currentFullText, in: element)
                    self.textMonitor?.updateSnapshot(self.currentFullText)
                }
                self.currentCorrectionIndex += 1
                self.showCurrentCorrection(commandName: commandName)
            }
        }

        card.onDismiss = { [weak self] in
            guard let self else { return }
            // Skip this correction, advance
            self.currentCorrectionIndex += 1
            self.showCurrentCorrection(commandName: commandName)
        }

        let anchor = elementAnchorPoint()
        lastElementFrame = lastCheckedElement.flatMap { bridge.getElementFrame($0) }
        card.show(
            commandName: label,
            originalText: correction.original,
            correctedText: correction.corrected,
            near: anchor,
            suggestionCount: remaining
        )
    }

    private func finishCorrections() {
        stopPositionTracking()
        SuggestionCard.shared.dismiss()
        pendingCorrections = []
        currentCorrectionIndex = 0
        lastElementFrame = nil
        // Update snapshot so we don't re-trigger
        if let element = lastCheckedElement,
           let currentText = bridge.readValue(from: element) {
            textMonitor?.updateSnapshot(currentText)
        }
        status = .idle
        DebugLog.log("[RealtimeCoordinator] Corrections finished")
    }

    /// Find a normalized sentence in raw text by matching words while allowing whitespace differences.
    private func findNormalizedRange(of needle: String, in haystack: String) -> Range<String.Index>? {
        let needleWords = needle.split(separator: " ").map(String.init)
        guard let firstWord = needleWords.first else { return nil }

        var searchStart = haystack.startIndex
        while let wordRange = haystack.range(of: firstWord, range: searchStart..<haystack.endIndex) {
            // Try to match all words from this position
            var currentIndex = wordRange.lowerBound
            var matched = true
            for word in needleWords {
                // Skip whitespace
                while currentIndex < haystack.endIndex && haystack[currentIndex].isWhitespace {
                    currentIndex = haystack.index(after: currentIndex)
                }
                guard currentIndex < haystack.endIndex else { matched = false; break }

                let remaining = haystack[currentIndex...]
                if remaining.hasPrefix(word) {
                    currentIndex = haystack.index(currentIndex, offsetBy: word.count)
                } else {
                    matched = false
                    break
                }
            }
            if matched {
                return wordRange.lowerBound..<currentIndex
            }
            searchStart = haystack.index(after: wordRange.lowerBound)
        }
        return nil
    }

    // MARK: - Positioning

    /// Compute an anchor point just below the focused text element (in AppKit screen coords).
    private func elementAnchorPoint() -> NSPoint? {
        guard let element = lastCheckedElement,
              let frame = bridge.getElementFrame(element) else { return nil }
        let screenHeight = NSScreen.main?.frame.height ?? 0
        // AX uses top-left origin; convert to AppKit bottom-left origin.
        let bottomY = screenHeight - frame.origin.y - frame.size.height
        return NSPoint(x: frame.origin.x + 4, y: bottomY)
    }

    /// Bottom-right corner of the text element — for the status bubble.
    private func elementBottomRight() -> NSPoint? {
        guard let element = lastCheckedElement,
              let frame = bridge.getElementFrame(element) else { return nil }
        let screenHeight = NSScreen.main?.frame.height ?? 0
        let bottomY = screenHeight - frame.origin.y - frame.size.height
        return NSPoint(x: frame.origin.x + frame.size.width - 80, y: bottomY)
    }

    /// Re-read the element frame and reposition the indicator if it moved.
    private func updateIndicatorPosition() {
        guard !pendingCorrections.isEmpty,
              let element = lastCheckedElement,
              let currentFrame = bridge.getElementFrame(element) else { return }

        if let lastFrame = lastElementFrame, lastFrame != currentFrame {
            lastElementFrame = currentFrame
            if let anchor = elementAnchorPoint() {
                SuggestionCard.shared.updatePosition(near: anchor)
            }
        }
    }

    /// Start a lightweight timer to track element position while corrections are pending.
    private func startPositionTracking() {
        stopPositionTracking()
        positionTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateIndicatorPosition()
            }
        }
    }

    /// Stop position tracking.
    private func stopPositionTracking() {
        positionTimer?.invalidate()
        positionTimer = nil
    }

    // MARK: - Element Changed

    private func handleElementChanged() {
        checkTask?.cancel()
        checkTask = nil
        lastCheckedElement = nil
        stopPositionTracking()
        pendingCorrections = []
        currentCorrectionIndex = 0
        lastElementFrame = nil
        status = .idle
        SuggestionCard.shared.dismiss()
        StatusBubble.shared.dismiss()
    }

    // MARK: - App Switch

    @objc private func activeAppDidChange(_ notification: Notification) {
        checkTask?.cancel()
        checkTask = nil
        lastCheckedElement = nil
        stopPositionTracking()
        pendingCorrections = []
        currentCorrectionIndex = 0
        lastElementFrame = nil
        status = .idle
        SuggestionCard.shared.dismiss()
        StatusBubble.shared.dismiss()
    }

    // MARK: - Power Management

    private func startPowerMonitoring() {
        powerCheckTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkIdleState()
                self?.adjustForPowerState()
            }
        }
    }

    private func stopPowerMonitoring() {
        powerCheckTimer?.invalidate()
        powerCheckTimer = nil
        consecutiveSlowInferences = 0
        isIdleMode = false
    }

    private func adjustForPowerState() {
        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            let current = textMonitor?.pollInterval ?? RealtimeCoordinator.defaultPollInterval
            let target = RealtimeCoordinator.lowPowerPollInterval
            if current < target {
                textMonitor?.pollInterval = target
            }
        }
    }

    private func trackInferenceLatency(_ elapsed: TimeInterval) {
        if elapsed > RealtimeCoordinator.slowInferenceThreshold {
            consecutiveSlowInferences += 1
            let newInterval = min(
                (textMonitor?.pollInterval ?? RealtimeCoordinator.defaultPollInterval) + 1.0,
                RealtimeCoordinator.idlePollInterval
            )
            textMonitor?.pollInterval = newInterval
        } else {
            consecutiveSlowInferences = 0
            if !isIdleMode && !ProcessInfo.processInfo.isLowPowerModeEnabled {
                textMonitor?.pollInterval = RealtimeCoordinator.defaultPollInterval
            }
        }

        if consecutiveSlowInferences >= RealtimeCoordinator.maxConsecutiveSlow {
            logger.warning("[RealtimeCoordinator] Pausing: inference consistently too slow")
            textMonitor?.pause()
            Task {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                await MainActor.run {
                    self.consecutiveSlowInferences = 0
                    self.textMonitor?.resume()
                }
            }
        }
    }

    private func checkIdleState() {
        let timeSinceLastChange = Date().timeIntervalSince(lastChangeTime)
        if timeSinceLastChange > RealtimeCoordinator.idleThreshold && !isIdleMode {
            isIdleMode = true
            textMonitor?.pollInterval = RealtimeCoordinator.idlePollInterval
        }
    }
}
