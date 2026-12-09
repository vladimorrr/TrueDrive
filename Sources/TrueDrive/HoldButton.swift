// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import AppKit
import SwiftUI

/// A button that only fires after being held down for `duration` seconds.
///
/// Built to be impossible to trigger by accident:
/// * no keyboard shortcut, no default-button behaviour, no instant accessibility action
/// * releasing early, dragging the pointer off the button, the app losing focus
///   or the view disappearing all cancel and reset it
/// * it fires at most once per press; the pointer must be released before it re-arms
struct HoldToConfirmButton: View {
    let title: String
    var duration: Double = 3
    var tint: Color = Palette.caution
    var symbol = "hand.tap"
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var start: Date?
    @State private var progress: Double = 0
    @State private var fired = false
    @State private var timer: Timer?
    @State private var size: CGSize = .zero

    private var holding: Bool { start != nil }

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint.opacity(0.15))
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint)
                    .frame(width: geo.size.width * progress)
                    .onAppear { size = geo.size }
                    .onChange(of: geo.size) { size = $0 }
            }
            HStack(spacing: 6) {
                Image(systemName: fired ? "checkmark" : (holding ? "hand.tap.fill" : symbol))
                Text(fired ? "Confirmed" : (holding ? "Keep holding… \(max(1, Int(ceil(duration * (1 - progress)))))" : title))
                    .monospacedDigit()
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(progress > 0.45 || fired ? Color.white : tint)
            .frame(maxWidth: .infinity)
        }
        .frame(height: 36)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .opacity(isEnabled ? 1 : 0.45)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    let inside = value.location.x >= -6 && value.location.y >= -6
                        && value.location.x <= size.width + 6 && value.location.y <= size.height + 6
                    if !inside { reset(); return }
                    if !holding && !fired { begin() }
                }
                .onEnded { _ in
                    fired = false
                    reset()
                }
        )
        .onDisappear { reset(); fired = false }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in reset() }
        .help("Press and hold for \(Int(duration)) seconds")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(title). Press and hold for \(Int(duration)) seconds."))
    }

    private func begin() {
        guard isEnabled else { return }
        start = Date()
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in
            Task { @MainActor in tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        guard let start, isEnabled else { reset(); return }
        progress = min(1, Date().timeIntervalSince(start) / duration)
        if progress >= 1 && !fired {
            fired = true
            timer?.invalidate(); timer = nil
            self.start = nil
            action()
        }
    }

    private func reset() {
        timer?.invalidate()
        timer = nil
        start = nil
        if !fired { withAnimation(.easeOut(duration: 0.18)) { progress = 0 } }
    }
}
