// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import AppKit
import DriveCore
import SwiftUI

struct Card<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.border))
    }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
    }
}

/// Circular health gauge with the score and status word in the middle.
struct RingGauge: View {
    let value: Double?          // 0…1, nil = unknown
    let color: Color
    let centerTop: String
    let centerBottom: String
    var size: CGFloat = 170
    var line: CGFloat = 13

    var body: some View {
        ZStack {
            Circle().stroke(Palette.track, lineWidth: line)
            Circle()
                .trim(from: 0, to: value ?? 0)
                .stroke(AngularGradient(colors: [color.opacity(0.65), color], center: .center),
                        style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.8), value: value)
            VStack(spacing: 2) {
                Text(centerTop)
                    .font(.rounded(size * 0.24, .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(centerBottom)
                    .font(.system(size: size * 0.085, weight: .heavy))
                    .tracking(1.2)
                    .foregroundStyle(color)
            }
        }
        .frame(width: size, height: size)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var detail: String? = nil
    var symbol: String
    var tint: Color = Palette.accent
    var trend: [Double]? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
                Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(.rounded(17)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                if let detail { Text(detail).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1) }
            }
        }
        .padding(11)
        .background(alignment: .bottom) {
            if let trend, trend.count > 1 {
                Sparkline(values: trend, color: tint).frame(height: 20).opacity(0.55).padding(.horizontal, 1).padding(.bottom, 1)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.border))
    }
}

struct Sparkline: View {
    let values: [Double]
    var color: Color = Palette.accent
    var fill = true

    var body: some View {
        GeometryReader { geo in
            let lo = values.min() ?? 0, hi = values.max() ?? 1
            let span = max(hi - lo, hi * 0.05, 0.0001)
            let pts: [CGPoint] = values.enumerated().map { i, v in
                CGPoint(x: geo.size.width * CGFloat(i) / CGFloat(max(values.count - 1, 1)),
                        y: geo.size.height * (1 - CGFloat((v - lo) / span) * 0.9) - 1)
            }
            ZStack {
                if fill {
                    Path { p in
                        guard let first = pts.first else { return }
                        p.move(to: CGPoint(x: first.x, y: geo.size.height))
                        pts.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: pts.last!.x, y: geo.size.height))
                    }
                    .fill(LinearGradient(colors: [color.opacity(0.25), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                }
                Path { p in
                    guard let first = pts.first else { return }
                    p.move(to: first)
                    pts.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = Palette.accent
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(minHeight: 32)
            .background(tint.opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.4),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(enabled ? Palette.accent : Color.secondary)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(minHeight: 32)
            .background(Palette.accentSoft.opacity(configuration.isPressed ? 0.6 : 1),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

struct ProgressBar: View {
    let value: Double
    var tint: Color = Palette.accent
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.track)
                Capsule().fill(tint).frame(width: max(6, geo.size.width * min(max(value, 0), 1)))
                    .animation(.linear(duration: 0.2), value: value)
            }
        }
        .frame(height: 8)
    }
}

/// Banner explaining why a write test is unavailable.
struct NoticeBanner: View {
    let symbol: String
    let text: String
    var tint: Color = Palette.accent
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tint).font(.system(size: 14, weight: .semibold))
            Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Live metrics strip shown while any test runs: elapsed, time left, speed, temperature.
struct LiveMonitor: View {
    let startedAt: Date?
    let secondsLeft: Double?
    let speed: Double
    let history: SpeedHistory
    let temperatures: [Double]
    var compact = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(alignment: .leading, spacing: 10) {
                let cols = compact ? 2 : 4
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: cols), spacing: 8) {
                    metric("Elapsed", startedAt.map { ByteFormat.duration(ctx.date.timeIntervalSince($0)) } ?? "—", "clock")
                    metric("Time left", secondsLeft.map { $0.isFinite ? "~" + ByteFormat.duration($0) : "estimating…" } ?? "—", "hourglass")
                    metric("Speed now", ByteFormat.speed(speed), "bolt.fill")
                    if let t = temperatures.last {
                        metric("Temperature", AppState.shared.temperatureString(t), "thermometer.medium", tint: t >= 70 ? Palette.caution : Palette.accent)
                    } else {
                        metric("Average", ByteFormat.speed(history.average), "chart.line.uptrend.xyaxis")
                    }
                }
                if history.values.count > 2 {
                    Sparkline(values: history.values).frame(height: compact ? 44 : 56)
                    HStack {
                        Text("Avg \(ByteFormat.speed(history.average))")
                        Spacer()
                        Text("Peak \(ByteFormat.speed(history.peak))")
                    }
                    .font(.system(size: 10.5)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
    }

    private func metric(_ title: String, _ value: String, _ symbol: String, tint: Color = Palette.accent) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(title, systemImage: symbol).font(.system(size: 10.5)).foregroundStyle(.secondary).labelStyle(TightLabel(tint: tint))
            Text(value).font(.rounded(15)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TightLabel: LabelStyle {
    var tint: Color = Palette.accent
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon.foregroundStyle(tint); configuration.title }
    }
}

/// Light / Dark pill toggle.
struct AppearanceToggle: View {
    @Binding var appearance: String
    var body: some View {
        HStack(spacing: 2) {
            seg("sun.max.fill", "light")
            seg("moon.fill", "dark")
        }
        .padding(2)
        .background(Palette.track, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .help("Light / Dark appearance")
    }
    private func seg(_ symbol: String, _ value: String) -> some View {
        let on = appearance == value || (appearance == "system" && value == "light")
        return Button { withAnimation(.easeOut(duration: 0.15)) { appearance = value } } label: {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(on ? Palette.accent : Color.secondary)
                .frame(width: 24, height: 18)
                .background(on ? Palette.card : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .shadow(color: .black.opacity(on ? 0.08 : 0), radius: 1, y: 0.5)
        }
        .buttonStyle(.plain)
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 22)
                .background(Palette.track, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// Gives SwiftUI access to the hosting NSWindow (for compact/full resizing).
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { if let w = v.window { onWindow(w) } }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct KeyValueRow: View {
    let key: String
    let value: String
    var mono = false
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .font(mono ? .system(size: 12, design: .monospaced) : .system(size: 12))
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .font(.system(size: 12))
        .padding(.vertical, 3)
    }
}

/// Explains why a write test can't run on a drive and offers the right fix.
struct WriteUnavailableBanner: View {
    @EnvironmentObject private var state: AppState
    let drive: DriveInfo
    @State private var repairing = false

    var body: some View {
        if let block = state.writeBlock(drive) {
            NoticeBanner(symbol: drive.isMediaWritable ? "lock.fill" : "lock.trianglebadge.exclamationmark.fill", text: block,
                         tint: drive.isMediaWritable ? Palette.accent : Palette.caution)
        } else if let ro = drive.volumes.first(where: { $0.isReadOnly && !$0.isBoot }) {
            VStack(alignment: .leading, spacing: 10) {
                NoticeBanner(symbol: "exclamationmark.triangle.fill",
                             text: "\u{201C}\(ro.name)\u{201D} is mounted read-only, usually because the drive wasn't ejected safely last time. Repair checks and fixes the file system without erasing anything.",
                             tint: Palette.caution)
                HStack(spacing: 8) {
                    Button { repair(ro) } label: {
                        Label(repairing ? "Repairing…" : "Repair Volume", systemImage: "bandage")
                    }
                    .buttonStyle(PrimaryButtonStyle()).disabled(repairing || state.isBusy)
                    Button("Erase / Format…") { state.modal = .erase(drive) }.buttonStyle(SecondaryButtonStyle())
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                NoticeBanner(symbol: "exclamationmark.triangle.fill",
                             text: "There's no volume on this drive to test. Format it first (exFAT works everywhere), then come back.",
                             tint: Palette.caution)
                Button("Erase / Format…") { state.modal = .erase(drive) }.buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private func repair(_ v: VolumeInfo) {
        repairing = true
        let policy = state.policy
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try DiskFormatter.repair(v, on: drive, policy: policy) { _ in } }
            DispatchQueue.main.async {
                repairing = false
                switch result {
                case .success: state.show(Toast(kind: .info("\u{201C}\(v.name)\u{201D} was repaired", "checkmark.circle.fill", Palette.good)), for: 4)
                case .failure(let e): state.show(Toast(kind: .info("Repair failed: \(e.localizedDescription)", "xmark.octagon.fill", Palette.bad)), for: 7)
                }
                state.refresh()
            }
        }
    }
}
