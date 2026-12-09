// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import AppKit
import DriveCore
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var state: AppState
    @State private var window: NSWindow?

    static let fullSize = NSSize(width: 900, height: 620)
    static let compactSize = NSSize(width: 360, height: 660)

    var body: some View {
        ZStack {
            Group {
                if state.compact { CompactLayout() } else { FullLayout() }
            }
            OverlayHost(compact: state.compact)
        }
        .frame(minWidth: state.compact ? 330 : 760, minHeight: state.compact ? 540 : 540)
        .background(Palette.background)
        .ignoresSafeArea()
        .background(WindowAccessor { w in
            window = w
            state.window = w
            state.applyWindowLevel()
            w.isMovableByWindowBackground = true
            w.titlebarAppearsTransparent = true
            if state.compact { resize(compact: true, animate: false) }
        })
        .onChange(of: state.compact) { resize(compact: $0, animate: true) }
        .onChange(of: state.appearance) { _ in state.applyAppearance() }
        .onChange(of: state.showDiskImages) { _ in state.refresh() }
    }

    private func resize(compact: Bool, animate: Bool) {
        guard let w = window else { return }
        let size = compact ? Self.compactSize : Self.fullSize
        var frame = w.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: w.frame.minX, y: w.frame.maxY - frame.height) // keep top-left fixed
        if let screen = w.screen?.visibleFrame {
            frame.origin.x = min(max(frame.origin.x, screen.minX), screen.maxX - frame.width)
            frame.origin.y = max(frame.origin.y, screen.minY)
        }
        w.setFrame(frame, display: true, animate: animate)
    }
}

// MARK: - Full layout

private struct FullLayout: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        HStack(spacing: 0) {
            Sidebar().frame(width: 236)
            Rectangle().fill(Palette.border).frame(width: 1)
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    TabBar()
                    Spacer()
                    WindowControls()
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 10)
                ToolContent(compact: false)
            }
        }
    }
}

private struct Sidebar: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 34) // traffic lights
            HStack {
                SectionLabel("Drives")
                Spacer()
                Button { state.refresh() } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("Refresh drives (⌘R)")
            }
            .padding(.horizontal, 16).padding(.bottom, 8)

            GeometryReader { geo in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(state.drives) { d in
                            DriveRow(drive: d, selected: d.id == state.selected?.id)
                                .onTapGesture { state.selectedID = d.id }
                                .contextMenu { DriveActions(drive: d) }
                        }
                        if state.drives.isEmpty {
                            Text("No drives found").font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 20)
                        }
                        // Blank space below the list. (Press and hold it for a while…)
                        Color.clear
                            .frame(maxWidth: .infinity, minHeight: 40, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .onLongPressGesture(minimumDuration: 10, maximumDistance: 30) { state.modal = .secret }
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: geo.size.height, alignment: .top)
                }
            }
            HStack(spacing: 8) {
                Button { NSWorkspace.shared.open(AppInfo.repoURL) } label: {
                    HStack(spacing: 8) {
                        AppMark(size: 18)
                        Text(AppInfo.name).font(.system(size: 12, weight: .semibold))
                        Text(AppInfo.version).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open \(AppInfo.name) on GitHub")
                Spacer()
                InfoButton()
                SettingsButton()
            }
            .padding(14)
        }
        .background(Palette.sidebar)
    }
}

struct DriveRow: View {
    @EnvironmentObject private var state: AppState
    let drive: DriveInfo
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: drive.symbolName)
                .font(.system(size: 17))
                .foregroundStyle(selected ? Palette.accent : Color.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(drive.displayName).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if state.busyDriveID == drive.id {
                ProgressView().controlSize(.mini)
            } else if state.loadingHealth.contains(drive.id) {
                ProgressView().controlSize(.mini)
            } else if let r = state.reports[drive.id] {
                StatusDot(status: r.status)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(selected ? Palette.card : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(selected ? Palette.border : .clear))
        .contentShape(Rectangle())
    }

    private var subtitle: String {
        var parts = [ByteFormat.string(drive.sizeBytes), drive.bus.label]
        if let v = drive.volumes.first { parts.append(v.name) }
        return parts.joined(separator: " · ")
    }
}

struct StatusDot: View {
    let status: HealthStatus
    var body: some View {
        Circle()
            .fill(status == .unknown ? Color.clear : status.color)
            .overlay(Circle().strokeBorder(status.color, lineWidth: status == .unknown ? 1.5 : 0))
            .frame(width: 9, height: 9)
            .help("Health: \(status.rawValue.capitalized)")
    }
}

/// Small rounded-square mark used in the UI (mirrors the app icon).
struct AppMark: View {
    var size: CGFloat = 18
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0x6CB4FF), Color(hex: 0x2F7FF0)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(Image(systemName: "waveform.path.ecg").font(.system(size: size * 0.55, weight: .bold)).foregroundStyle(.white))
            .frame(width: size, height: size)
    }
}

struct SettingsButton: View {
    @EnvironmentObject private var state: AppState
    var body: some View {
        Button { state.modal = .settings } label: {
            Image(systemName: "gearshape").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                .frame(width: 24, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Settings (⌘,)")
    }
}

struct InfoButton: View {
    @EnvironmentObject private var state: AppState
    var body: some View {
        Button { state.modal = .about } label: {
            Image(systemName: "info.circle").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                .frame(width: 24, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("About \(AppInfo.name)")
    }
}

struct WindowControls: View {
    @EnvironmentObject private var state: AppState
    var body: some View {
        HStack(spacing: 8) {
            AppearanceToggle(appearance: Binding(get: { state.appearance }, set: { state.appearance = $0 }))
            IconButton(symbol: state.compact ? "rectangle.expand.vertical" : "rectangle.portrait",
                       help: state.compact ? "Full window (⇧⌘M)" : "Compact window (⇧⌘M)") {
                state.compact.toggle()
            }
        }
    }
}

private struct TabBar: View {
    @EnvironmentObject private var state: AppState
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Tool.allCases) { t in
                let on = state.tool == t
                Button { state.tool = t } label: {
                    Label(t.title, systemImage: t.symbol)
                        .font(.system(size: 12, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Palette.accent : Color.secondary)
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(on ? Palette.card : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .shadow(color: .black.opacity(on ? 0.06 : 0), radius: 1, y: 0.5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Palette.track, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

// MARK: - Compact layout

private struct CompactLayout: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Spacer()
                InfoButton()
                SettingsButton()
                WindowControls()
            }
            .padding(.leading, 78).padding(.trailing, 12).padding(.top, 7).frame(height: 32)

            HStack(spacing: 8) {
                DrivePicker()
                if let d = state.selected { DriveActionsButton(drive: d) }
            }
            .padding(.horizontal, 12)
            CompactTabBar().padding(.horizontal, 12)
            ToolContent(compact: true)
        }
    }
}

private struct DrivePicker: View {
    @EnvironmentObject private var state: AppState
    var body: some View {
        Menu {
            ForEach(state.drives) { d in
                Button { state.selectedID = d.id } label: {
                    Label("\(d.displayName) — \(ByteFormat.string(d.sizeBytes))", systemImage: d.symbolName)
                }
            }
            Divider()
            Button("Refresh Drives") { state.refresh() }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: state.selected?.symbolName ?? "externaldrive")
                    .font(.system(size: 18)).foregroundStyle(Palette.accent).frame(width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(state.selected?.displayName ?? "No drive").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if let d = state.selected {
                        Text("\(ByteFormat.string(d.sizeBytes)) · \(d.bus.label)").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let d = state.selected, let r = state.reports[d.id] { StatusDot(status: r.status) }
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            }
            .padding(10)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.border))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }
}

private struct CompactTabBar: View {
    @EnvironmentObject private var state: AppState
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Tool.allCases) { t in
                let on = state.tool == t
                Button { state.tool = t } label: {
                    VStack(spacing: 3) {
                        Image(systemName: t.symbol).font(.system(size: 13, weight: .semibold))
                        Text(t.shortTitle).font(.system(size: 10, weight: on ? .semibold : .medium))
                    }
                    .foregroundStyle(on ? Palette.accent : Color.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                    .background(on ? Palette.card : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Palette.track, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

// MARK: - Content

struct ToolContent: View {
    @EnvironmentObject private var state: AppState
    let compact: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let drive = state.selected {
                    if !compact { DriveHeader(drive: drive) }
                    switch state.tool {
                    case .health: HealthView(drive: drive, compact: compact)
                    case .fakeCheck: FakeCheckView(drive: drive, compact: compact, job: state.capacity)
                    case .speed: SpeedView(drive: drive, compact: compact, job: state.bench)
                    case .scan: ScanView(drive: drive, compact: compact, job: state.scan)
                    }
                } else {
                    EmptyState()
                }
            }
            .padding(.horizontal, compact ? 12 : 18)
            .padding(.bottom, 18)
            .padding(.top, compact ? 0 : 2)
        }
    }
}

struct DriveHeader: View {
    @EnvironmentObject private var state: AppState
    let drive: DriveInfo
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: drive.symbolName)
                .font(.system(size: 22)).foregroundStyle(Palette.accent)
                .frame(width: 44, height: 44)
                .background(Palette.accentSoft, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(drive.displayName).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                HStack(spacing: 6) {
                    Chip(ByteFormat.string(drive.sizeBytes))
                    Chip(drive.bus.label)
                    Chip(drive.isInternal ? (drive.isRemovableMedia ? "Built-in reader" : "Internal") : "External")
                    if drive.containsBootVolume { Chip("macOS drive", tint: Palette.accent) }
                    if drive.isSlowLink, drive.usbLinkSpeed != nil { Chip("USB 2.0 link", tint: Palette.caution) }
                    ForEach(drive.mediaLabels, id: \.self) { Chip($0) }
                    ForEach(drive.systemContents, id: \.self) { c in
                        Chip(c == .timeMachine ? "Time Machine" : c == .windows ? "Windows" : c == .linux ? "Linux" : "macOS install", tint: Palette.accent)
                    }
                    if let v = drive.volumes.first {
                        Text("\(v.name) · \(ByteFormat.string(v.freeBytes)) free")
                            .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            Spacer()
            if drive.isExternal && !drive.containsBootVolume {
                IconButton(symbol: "eject", help: "Eject \(drive.displayName)") { state.eject(drive) }
                    .disabled(state.busyDriveID == drive.id)
            }
            DriveActionsButton(drive: drive)
        }
    }
}

struct Chip: View {
    let text: String
    var tint: Color = .secondary
    init(_ text: String, tint: Color = .secondary) { self.text = text; self.tint = tint }
    var body: some View {
        Text(text).font(.system(size: 10.5, weight: .medium)).foregroundStyle(tint)
            .padding(.horizontal, 7).padding(.vertical, 2.5)
            .background(Palette.track, in: Capsule())
    }
}

private struct EmptyState: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "externaldrive.badge.questionmark").font(.system(size: 34)).foregroundStyle(Palette.accent)
            Text("No drives found").font(.system(size: 15, weight: .semibold))
            Text("Connect a drive, USB stick or SD card. It will show up here automatically.")
                .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.top, 80)
    }
}

/// Shown on a tool tab when another test is already running.
struct BusyElsewhereBanner: View {
    @EnvironmentObject private var state: AppState
    var body: some View {
        if let id = state.busyDriveID, let d = state.drives.first(where: { $0.id == id }) {
            NoticeBanner(symbol: "hourglass", text: "A test is running on \(d.displayName). Run one test at a time for accurate results.")
        }
    }
}
