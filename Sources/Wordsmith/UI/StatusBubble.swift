// Sources/Wordsmith/UI/StatusBubble.swift
import AppKit
import SwiftUI

/// A small floating status bubble that appears near the focused text field,
/// showing the current monitoring state (processing, checked, has fixes, etc.).
@MainActor
final class StatusBubble {

    static let shared = StatusBubble()

    private var panel: NSPanel?
    private var hideWorkItem: DispatchWorkItem?
    private var currentStatus: MonitoringStatus = .off

    private init() {}

    // MARK: - Show / Update

    /// Update the status bubble near the given anchor point.
    func update(status: MonitoringStatus, near anchor: NSPoint?) {
        currentStatus = status

        switch status {
        case .off, .idle:
            dismiss()
            return
        case .processing, .hasFixes, .noIssues:
            break
        }

        hideWorkItem?.cancel()
        hideWorkItem = nil

        let content = StatusBubbleContent(status: status)
        let hostingView = NSHostingView(rootView: content)
        hostingView.setFrameSize(hostingView.fittingSize)
        let panelSize = hostingView.fittingSize

        if let panel = self.panel {
            // Update existing panel content and position
            panel.contentView = hostingView
            panel.setContentSize(panelSize)
            if let anchor {
                positionPanel(panel, ofSize: panelSize, near: anchor)
            }
        } else {
            // Create new panel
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
            panel.ignoresMouseEvents = true
            panel.contentView = hostingView

            let refPoint = anchor ?? NSEvent.mouseLocation
            positionPanel(panel, ofSize: panelSize, near: refPoint)

            panel.orderFrontRegardless()
            self.panel = panel
        }

        // Auto-hide "no issues" after 2.5 seconds
        if status == .noIssues {
            let workItem = DispatchWorkItem { [weak self] in
                DispatchQueue.main.async {
                    self?.dismiss()
                }
            }
            hideWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: workItem)
        }
    }

    func dismiss() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        panel?.orderOut(nil)
        panel = nil
    }

    // MARK: - Positioning

    /// Position at bottom-right of the text element frame.
    private func positionPanel(_ panel: NSPanel, ofSize size: CGSize, near anchor: NSPoint) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor) }) ?? NSScreen.main else { return }
        let screenFrame = screen.visibleFrame

        // Place to the right of the anchor, slightly below
        var x = anchor.x + 8
        var y = anchor.y - size.height - 2

        if x + size.width > screenFrame.maxX {
            x = screenFrame.maxX - size.width - 8
        }
        if x < screenFrame.minX {
            x = screenFrame.minX + 8
        }
        if y < screenFrame.minY {
            y = anchor.y + 4
        }

        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

// MARK: - SwiftUI Content

struct StatusBubbleContent: View {
    let status: MonitoringStatus

    var body: some View {
        HStack(spacing: 4) {
            statusIcon
            statusText
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
        )
        .overlay(
            Capsule()
                .stroke(borderColor, lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.08), radius: 3, x: 0, y: 1)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch status {
        case .processing:
            ProgressView()
                .controlSize(.mini)
                .scaleEffect(0.6)
                .frame(width: 10, height: 10)
        case .hasFixes:
            Circle()
                .fill(Color.green)
                .frame(width: 6, height: 6)
        case .noIssues:
            Image(systemName: "checkmark")
                .font(.system(size: 8, weight: .bold))
                .foregroundColor(.green)
        default:
            EmptyView()
        }
    }

    private var statusText: some View {
        Text(label)
            .font(.system(size: 9.5, weight: .medium))
            .foregroundColor(.secondary)
    }

    private var label: String {
        switch status {
        case .off: return ""
        case .idle: return ""
        case .processing: return "Checking..."
        case .hasFixes: return "Fixes available"
        case .noIssues: return "Looks good"
        }
    }

    private var borderColor: Color {
        switch status {
        case .hasFixes: return Color.green.opacity(0.3)
        case .noIssues: return Color.green.opacity(0.2)
        default: return Color.primary.opacity(0.08)
        }
    }
}
