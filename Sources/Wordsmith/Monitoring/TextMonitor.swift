// Sources/Wordsmith/Monitoring/TextMonitor.swift
import AppKit
import ApplicationServices

/// Snapshot of the currently focused element, used to detect when the user moves to a different field.
struct FocusedElementSnapshot: Equatable {
    let pid: pid_t
    let role: String?
    let elementHash: Int
}

/// Polls the focused text element at a regular interval, detects text changes,
/// and fires a callback when the text has stabilized (debounced).
@MainActor
final class TextMonitor {

    // MARK: - Configuration

    var pollInterval: TimeInterval = 0.3
    var debounceInterval: TimeInterval = 0.4

    // MARK: - Callbacks

    /// Called when a debounced text change is detected.
    var onChange: ((TextChange) -> Void)?

    /// Called when the focused element changes.
    var onElementChanged: (() -> Void)?

    // MARK: - State

    private(set) var isRunning = false
    private var isPaused = false

    private let bridge: AccessibilityBridge
    private let detector: TextChangeDetector
    private var pollTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private var lastElementSnapshot: FocusedElementSnapshot?
    private var pendingChange: TextChange?

    // MARK: - Init

    init(bridge: AccessibilityBridge) {
        self.bridge = bridge
        self.detector = TextChangeDetector()
    }

    // MARK: - Control

    func start() {
        guard !isRunning else { return }
        isRunning = true
        isPaused = false
        startPolling()
    }

    func stop() {
        isRunning = false
        isPaused = false
        pollTask?.cancel()
        pollTask = nil
        debounceTask?.cancel()
        debounceTask = nil
        detector.reset()
        lastElementSnapshot = nil
        pendingChange = nil
    }

    func pause() {
        guard isRunning else { return }
        isPaused = true
        pollTask?.cancel()
        pollTask = nil
        debounceTask?.cancel()
        debounceTask = nil
    }

    func resume() {
        guard isRunning, isPaused else { return }
        isPaused = false
        startPolling()
    }

    /// Update the detector's snapshot without triggering a change.
    /// Call this after the user accepts a suggestion to prevent re-triggering.
    func updateSnapshot(_ text: String) {
        detector.setSnapshot(text)
    }

    // MARK: - Polling

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(nanoseconds: UInt64((self?.pollInterval ?? 1.0) * 1_000_000_000))
            }
        }
    }

    private func tick() {
        // 1. Get focused element
        guard let element = try? bridge.getFocusedElement(),
              bridge.isTextInputElement(element) else {
            return
        }

        // 2. Build snapshot and check for element change
        let currentSnapshot = buildSnapshot(for: element)
        if let lastSnapshot = lastElementSnapshot, currentSnapshot != lastSnapshot {
            // Element changed — reset detector, cancel debounce
            detector.reset()
            debounceTask?.cancel()
            debounceTask = nil
            pendingChange = nil
            lastElementSnapshot = currentSnapshot
            onElementChanged?()

            // Take initial snapshot and trigger rephrase on existing text
            if let text = bridge.readValue(from: element) {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                detector.setSnapshot(text)
                if !trimmed.isEmpty {
                    DebugLog.log("[TextMonitor] New element focused with \(text.count) chars, firing onChange")
                    let change = TextChange(previousText: "", fullText: text)
                    onChange?(change)
                }
            }
            return
        }
        // First element after start — also trigger rephrase on existing text
        if lastElementSnapshot == nil {
            lastElementSnapshot = currentSnapshot
            if let text = bridge.readValue(from: element) {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                detector.setSnapshot(text)
                if !trimmed.isEmpty {
                    DebugLog.log("[TextMonitor] Initial element with \(text.count) chars, firing onChange")
                    let change = TextChange(previousText: "", fullText: text)
                    onChange?(change)
                }
            }
            return
        }
        lastElementSnapshot = currentSnapshot

        // 3. Read text
        guard let text = bridge.readValue(from: element) else { return }

        // 4. Detect change
        guard let change = detector.detectChange(newText: text) else { return }

        DebugLog.log("[TextMonitor] Text changed (\(text.count) chars)")

        // 5. Check if this looks like a paste (large text jump) — fire immediately
        let lenDiff = abs(text.count - change.previousText.count)
        if lenDiff > 20 {
            DebugLog.log("[TextMonitor] Paste detected (\(lenDiff) char jump), firing immediately")
            debounceTask?.cancel()
            debounceTask = nil
            pendingChange = nil
            onChange?(change)
            return
        }

        // 6. Debounce — wait for typing to settle
        pendingChange = change
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((self?.debounceInterval ?? 1.5) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            if let pending = self?.pendingChange {
                DebugLog.log("[TextMonitor] Debounce complete, firing onChange")
                self?.onChange?(pending)
                self?.pendingChange = nil
            }
        }
    }

    // MARK: - Element Identity

    private func buildSnapshot(for element: AXUIElement) -> FocusedElementSnapshot {
        let pid = bridge.getFocusedAppPID() ?? 0
        let role = bridge.getElementRole(element)
        let description = bridge.getElementDescription(element) ?? ""
        let position = bridge.getElementPosition(element)

        var hasher = Hasher()
        hasher.combine(description)
        if let pos = position {
            hasher.combine(Int(pos.x))
            hasher.combine(Int(pos.y))
        }
        let elementHash = hasher.finalize()

        return FocusedElementSnapshot(pid: pid, role: role, elementHash: elementHash)
    }
}
