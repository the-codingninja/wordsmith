// Sources/Wordsmith/UI/SuggestionCard.swift
import AppKit
import SwiftUI

// MARK: - SuggestionCard (Two-stage Grammarly-style UX)

final class SuggestionCard {
    // Stage 1: small indicator panel (always visible when corrections exist)
    private var indicatorPanel: NSPanel?
    // Stage 2: full suggestion card panel (visible on hover)
    private var cardPanel: NSPanel?

    // Stored parameters so we can lazily build the expanded card
    private var storedCommandName: String = ""
    private var storedOriginalText: String = ""
    private var storedCorrectedText: String = ""
    private var storedAnchor: NSPoint?
    private var storedSuggestionCount: Int = 1

    // Hover grace period management
    private var hideCardWorkItem: DispatchWorkItem?
    private var isMouseInIndicator = false
    private var isMouseInCard = false

    var onAccept: ((String) -> Void)?
    var onDismiss: (() -> Void)?

    static let shared = SuggestionCard()

    private init() {}

    // MARK: - Show (Stage 1: Indicator only)

    /// Show the subtle indicator near an optional anchor point.
    /// The full suggestion card appears on hover.
    @MainActor
    func show(
        commandName: String,
        originalText: String,
        correctedText: String,
        near anchor: NSPoint? = nil,
        suggestionCount: Int = 1
    ) {
        dismiss()

        // Store parameters for deferred card creation
        storedCommandName = commandName
        storedOriginalText = originalText
        storedCorrectedText = correctedText
        storedAnchor = anchor
        storedSuggestionCount = suggestionCount

        showIndicator(near: anchor, suggestionCount: suggestionCount)
    }

    // MARK: - Dismiss

    @MainActor
    func dismiss() {
        hideCardWorkItem?.cancel()
        hideCardWorkItem = nil
        isMouseInIndicator = false
        isMouseInCard = false

        indicatorPanel?.orderOut(nil)
        indicatorPanel = nil

        cardPanel?.orderOut(nil)
        cardPanel = nil
    }

    // MARK: - Update Position

    /// Reposition the indicator (and card if visible) when the text element moves.
    @MainActor
    func updatePosition(near anchor: NSPoint) {
        storedAnchor = anchor
        if let panel = indicatorPanel {
            let panelSize = panel.frame.size
            positionPanel(panel, ofSize: panelSize, near: anchor, offsetY: -4)
        }
        if let card = cardPanel, let indicatorFrame = indicatorPanel?.frame {
            let cardSize = card.frame.size
            var x = indicatorFrame.origin.x
            var y = indicatorFrame.maxY + 4

            if let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(indicatorFrame) }) ?? NSScreen.main {
                let screenFrame = screen.visibleFrame
                if y + cardSize.height > screenFrame.maxY {
                    y = indicatorFrame.origin.y - cardSize.height - 4
                }
                if x + cardSize.width > screenFrame.maxX {
                    x = screenFrame.maxX - cardSize.width - 8
                }
                if x < screenFrame.minX {
                    x = screenFrame.minX + 8
                }
                if y < screenFrame.minY {
                    y = screenFrame.minY + 8
                }
            }
            card.setFrameOrigin(NSPoint(x: x, y: y))
        }
    }

    // MARK: - Stage 1: Indicator Panel

    @MainActor
    private func showIndicator(near anchor: NSPoint?, suggestionCount: Int) {
        let indicatorContent = SuggestionIndicator(
            suggestionCount: suggestionCount
        )

        let hostingView = NSHostingView(rootView: indicatorContent)
        hostingView.setFrameSize(hostingView.fittingSize)

        let panelSize = hostingView.fittingSize
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: panelSize),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false

        // Wrap hosting view in a tracking container for mouse events
        let trackingContainer = HoverTrackingView(frame: NSRect(origin: .zero, size: panelSize))
        trackingContainer.addSubview(hostingView)
        hostingView.frame = trackingContainer.bounds
        hostingView.autoresizingMask = [.width, .height]

        trackingContainer.onMouseEntered = { [weak self] in
            self?.handleIndicatorMouseEntered()
        }
        trackingContainer.onMouseExited = { [weak self] in
            self?.handleIndicatorMouseExited()
        }

        panel.contentView = trackingContainer

        // Position near anchor or fallback to mouse location
        let refPoint = anchor ?? NSEvent.mouseLocation
        positionPanel(panel, ofSize: panelSize, near: refPoint, offsetY: -4)

        panel.orderFrontRegardless()
        self.indicatorPanel = panel
    }

    // MARK: - Stage 2: Full Card Panel

    @MainActor
    private func showCard() {
        guard cardPanel == nil else { return }

        let content = SuggestionCardContent(
            commandName: storedCommandName,
            originalText: storedOriginalText,
            correctedText: storedCorrectedText,
            onAccept: { [weak self] text in
                self?.onAccept?(text)
                self?.dismiss()
            },
            onDismiss: { [weak self] in
                self?.onDismiss?()
                self?.dismiss()
            }
        )

        let hostingView = NSHostingView(rootView: content)
        hostingView.setFrameSize(hostingView.fittingSize)

        let panelSize = hostingView.fittingSize
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: panelSize),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false

        // Wrap in tracking container
        let trackingContainer = HoverTrackingView(frame: NSRect(origin: .zero, size: panelSize))
        trackingContainer.addSubview(hostingView)
        hostingView.frame = trackingContainer.bounds
        hostingView.autoresizingMask = [.width, .height]

        trackingContainer.onMouseEntered = { [weak self] in
            self?.handleCardMouseEntered()
        }
        trackingContainer.onMouseExited = { [weak self] in
            self?.handleCardMouseExited()
        }

        panel.contentView = trackingContainer

        // Position the card just above the indicator
        if let indicatorFrame = indicatorPanel?.frame {
            let cardOrigin = NSPoint(
                x: indicatorFrame.origin.x,
                y: indicatorFrame.maxY + 4
            )
            // Adjust if it goes off screen
            if let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(indicatorFrame) }) ?? NSScreen.main {
                let screenFrame = screen.visibleFrame
                var x = cardOrigin.x
                var y = cardOrigin.y

                // If card would go above screen, place it below indicator
                if y + panelSize.height > screenFrame.maxY {
                    y = indicatorFrame.origin.y - panelSize.height - 4
                }
                // Keep horizontally on screen
                if x + panelSize.width > screenFrame.maxX {
                    x = screenFrame.maxX - panelSize.width - 8
                }
                if x < screenFrame.minX {
                    x = screenFrame.minX + 8
                }
                if y < screenFrame.minY {
                    y = screenFrame.minY + 8
                }

                panel.setFrameOrigin(NSPoint(x: x, y: y))
            } else {
                panel.setFrameOrigin(cardOrigin)
            }
        } else {
            // Fallback: position near stored anchor
            let refPoint = storedAnchor ?? NSEvent.mouseLocation
            positionPanel(panel, ofSize: panelSize, near: refPoint, offsetY: 28)
        }

        panel.orderFrontRegardless()
        self.cardPanel = panel
    }

    @MainActor
    private func hideCard() {
        cardPanel?.orderOut(nil)
        cardPanel = nil
    }

    // MARK: - Hover State Management

    @MainActor
    private func handleIndicatorMouseEntered() {
        isMouseInIndicator = true
        hideCardWorkItem?.cancel()
        hideCardWorkItem = nil
        showCard()
    }

    @MainActor
    private func handleIndicatorMouseExited() {
        isMouseInIndicator = false
        scheduleHideCardIfNeeded()
    }

    @MainActor
    private func handleCardMouseEntered() {
        isMouseInCard = true
        hideCardWorkItem?.cancel()
        hideCardWorkItem = nil
    }

    @MainActor
    private func handleCardMouseExited() {
        isMouseInCard = false
        scheduleHideCardIfNeeded()
    }

    @MainActor
    private func scheduleHideCardIfNeeded() {
        hideCardWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                if !self.isMouseInIndicator && !self.isMouseInCard {
                    self.hideCard()
                }
            }
        }
        hideCardWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: workItem)
    }

    // MARK: - Panel Positioning

    @MainActor
    private func positionPanel(_ panel: NSPanel, ofSize panelSize: CGSize, near refPoint: NSPoint, offsetY: CGFloat) {
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(refPoint) }) ?? NSScreen.main {
            let screenFrame = screen.visibleFrame
            var x = refPoint.x
            var y = refPoint.y + offsetY

            // For negative offset (below ref point), adjust origin
            if offsetY < 0 {
                y = refPoint.y - panelSize.height + offsetY
            }

            // Keep on screen
            if x + panelSize.width > screenFrame.maxX {
                x = screenFrame.maxX - panelSize.width - 8
            }
            if x < screenFrame.minX {
                x = screenFrame.minX + 8
            }
            if y < screenFrame.minY {
                y = refPoint.y + 24
            }
            if y + panelSize.height > screenFrame.maxY {
                y = screenFrame.maxY - panelSize.height - 8
            }
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }
    }
}

// MARK: - HoverTrackingView

/// Custom NSView that detects mouse enter/exit via NSTrackingArea.
private final class HoverTrackingView: NSView {
    var onMouseEntered: (() -> Void)?
    var onMouseExited: (() -> Void)?

    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onMouseEntered?()
    }

    override func mouseExited(with event: NSEvent) {
        onMouseExited?()
    }
}

// MARK: - SuggestionIndicator (Stage 1 SwiftUI View)

struct SuggestionIndicator: View {
    let suggestionCount: Int

    private var label: String {
        suggestionCount == 1 ? "1 fix" : "\(suggestionCount) fixes"
    }

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(Color.green)
                .frame(width: 7, height: 7)

            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(.primary.opacity(0.75))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
        )
        .overlay(
            Capsule()
                .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.12), radius: 4, x: 0, y: 2)
    }
}

// MARK: - Full-Text SwiftUI Content

struct SuggestionCardContent: View {
    let commandName: String
    let originalText: String
    let correctedText: String
    let onAccept: (String) -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Scrollable diff area
            ScrollView {
                diffView
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 200)

            Divider()

            // Action bar
            HStack(spacing: 8) {
                Text(commandName)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)

                Spacer()

                Button(action: onDismiss) {
                    Text("Dismiss")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundColor(.secondary)
                .keyboardShortcut(.escape, modifiers: [])

                Button {
                    onAccept(correctedText)
                } label: {
                    Text("Accept")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.green))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: [])
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .frame(width: 480)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(.ultraThickMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private var diffView: some View {
        let segments = TextDiff.compute(original: originalText, corrected: correctedText)
        let combined = segments.map { segment -> Text in
            switch segment.type {
            case .unchanged:
                return Text(segment.text + " ")
                    .font(.system(size: 13))
                    .foregroundColor(.primary)
            case .removed:
                return Text(segment.text + " ")
                    .font(.system(size: 13))
                    .strikethrough(true, color: .red)
                    .foregroundColor(.red.opacity(0.6))
            case .added:
                return Text(segment.text + " ")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.green)
                    .underline(true, color: .green.opacity(0.4))
            }
        }
        if let first = combined.first {
            combined.dropFirst().reduce(first, +)
        }
    }
}
