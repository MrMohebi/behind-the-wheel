import AppKit
import SwiftUI

/// The "locking in 15 s" panel at the top of the screen. It floats over everything,
/// on every Space, without taking focus from what you're doing.
@MainActor
final class WarningPanel {
    static let shared = WarningPanel()
    private var panel: NSPanel?

    func show(lockAt: Date, total: TimeInterval, dryRun: Bool, onHere: @escaping () -> Void, onLockNow: @escaping () -> Void) {
        hide()
        let view = WarningView(lockAt: lockAt, total: max(1, total), dryRun: dryRun, onHere: onHere, onLockNow: onLockNow)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 420, height: 120)
        let p = NSPanel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.contentView = host
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            p.setFrameOrigin(NSPoint(x: f.midX - 210, y: f.maxY - 140))
        }
        p.orderFrontRegardless()
        panel = p
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct WarningView: View {
    let lockAt: Date
    let total: TimeInterval
    let dryRun: Bool
    let onHere: () -> Void
    let onLockNow: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { ctx in
            let left = max(0, lockAt.timeIntervalSince(ctx.date))
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 5)
                    Circle().trim(from: 0, to: min(1, left / total))
                        .stroke(Color.orange, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.2), value: left)
                    Text("\(Int(left.rounded(.up)))")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                .frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 6) {
                    Text(dryRun ? "Would lock soon (dry run)" : "Locking soon")
                        .font(.headline)
                    Text("Your face hasn't been seen. Look at the camera to stay unlocked.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("I'm here", action: onHere).keyboardShortcut(.defaultAction)
                        Button("Lock now", action: onLockNow)
                    }
                }
            }
            .padding(16)
            .frame(width: 420, height: 120, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.orange.opacity(0.7), lineWidth: 1.5))
        }
    }
}
