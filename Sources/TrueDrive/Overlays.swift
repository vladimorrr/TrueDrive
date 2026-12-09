// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import AppKit
import DriveCore
import SwiftUI

// MARK: - Drive actions (right-click menu + "…" button)

struct DriveActions: View {
    @EnvironmentObject private var state: AppState
    let drive: DriveInfo

    var body: some View {
        Button { state.select(drive, tool: .health) } label: { Label("Check Health", systemImage: Tool.health.symbol) }
        Button { state.select(drive, tool: .fakeCheck) } label: { Label("Fake Check", systemImage: Tool.fakeCheck.symbol) }
        Button { state.select(drive, tool: .speed) } label: { Label("Speed Test", systemImage: Tool.speed.symbol) }
        Button { state.select(drive, tool: .scan) } label: { Label("Surface Scan", systemImage: Tool.scan.symbol) }
        Divider()
        if let v = drive.volumes.first {
            Button { NSWorkspace.shared.open(URL(fileURLWithPath: v.mountPath)) } label: { Label("Show in Finder", systemImage: "folder") }
        }
        Button { state.copySummary(drive) } label: { Label("Copy Drive Info", systemImage: "doc.on.doc") }
        Button { state.saveReport(drive) } label: { Label("Save Report…", systemImage: "doc.text") }
        if drive.isExternal && !drive.containsBootVolume {
            Button { state.eject(drive) } label: { Label("Eject", systemImage: "eject") }
                .disabled(state.busyDriveID == drive.id)
        }
        Divider()
        if let r = state.fakeResults[drive.key], r.safeFixBytes >= 64 << 20 {
            Button { state.modal = .fix(drive, r) } label: { Label("Fix Fake Capacity…", systemImage: "wrench.and.screwdriver") }
                .disabled(!state.canWrite(drive) || state.isBusy)
        }
        Button { state.modal = .erase(drive) } label: {
            Label(state.canWrite(drive) ? "Erase / Format…" : "Erase / Format… (protected)", systemImage: "eraser")
        }
        .disabled(!state.canWrite(drive) || state.isBusy)
    }
}

struct DriveActionsButton: View {
    @EnvironmentObject private var state: AppState
    let drive: DriveInfo
    var body: some View {
        Menu { DriveActions(drive: drive) } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 24)
                .background(Palette.track, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Drive actions")
    }
}

// MARK: - Overlay host

struct OverlayHost: View {
    @EnvironmentObject private var state: AppState
    let compact: Bool

    var body: some View {
        ZStack {
            if let modal = state.modal {
                Color.black.opacity(0.28).ignoresSafeArea()
                    .onTapGesture { if case .erase = modal {} else if case .fix = modal {} else { state.modal = nil } }
                    .transition(.opacity)
                Group {
                    switch modal {
                    case .erase(let d): DiskActionPanel(drive: d, fix: nil, compact: compact)
                    case .fix(let d, let r): DiskActionPanel(drive: d, fix: r, compact: compact)
                    case .settings: SettingsPanel(compact: compact)
                    case .about: AboutPanel(compact: compact)
                    case .secret: SecretPanel()
                    }
                }
                .id(modal.id)
                .transition(.scale(scale: 0.96).combined(with: .opacity))
            }
            VStack {
                Spacer()
                if let toast = state.toast {
                    ToastView(toast: toast, compact: compact)
                        .padding(.horizontal, 12).padding(.bottom, 14)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .id(toast.id)
                }
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.86), value: state.modal?.id)
    }
}

/// Shared look for popup windows inside the app.
struct PopupCard<Content: View>: View {
    let compact: Bool
    var width: CGFloat = 460
    var height: CGFloat? = nil
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: compact ? .infinity : width)
            .frame(height: height)
            .background(Palette.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.border))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 30, y: 10)
            .padding(compact ? 10 : 24)
    }
}

struct CloseButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                .frame(width: 22, height: 22).background(Palette.track, in: Circle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .help("Close (Esc)")
    }
}

// MARK: - Toast

struct ToastView: View {
    @EnvironmentObject private var state: AppState
    let toast: Toast
    let compact: Bool

    var body: some View {
        Group {
            switch toast.kind {
            case .newDevice(let d): newDevice(d)
            case .info(let text, let symbol, let tint): info(text, symbol, tint)
            }
        }
        .padding(12)
        .frame(maxWidth: compact ? .infinity : 460)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.border))
        .shadow(color: .black.opacity(0.14), radius: 16, y: 6)
        .onHover { inside in inside ? state.pauseToastDismiss() : state.scheduleToastDismiss(after: 4) }
    }

    private func newDevice(_ d: DriveInfo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: d.symbolName).font(.system(size: 18)).foregroundStyle(Palette.accent)
                    .frame(width: 36, height: 36)
                    .background(Palette.accentSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("New device connected").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    Text(d.displayName).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                    Text([ByteFormat.string(d.sizeBytes), d.bus.label, d.volumes.first?.fileSystem.uppercased()].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                closeButton
            }
            HStack(spacing: 6) {
                action("Health", Tool.health, d)
                action("Fake Check", Tool.fakeCheck, d)
                action("Speed", Tool.speed, d)
                if !compact { action("Scan", Tool.scan, d) }
            }
        }
    }

    private func action(_ title: String, _ tool: Tool, _ d: DriveInfo) -> some View {
        Button { state.select(d, tool: tool); state.dismissToast() } label: {
            Text(title).frame(maxWidth: .infinity)
        }
        .buttonStyle(SecondaryButtonStyle())
    }

    private func info(_ text: String, _ symbol: String, _ tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
            Text(text).font(.system(size: 12.5, weight: .medium)).lineLimit(2)
            Spacer(minLength: 0)
            closeButton
        }
    }

    private var closeButton: some View {
        Button { state.dismissToast() } label: {
            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                .frame(width: 20, height: 20).background(Palette.track, in: Circle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Settings (popup)

struct SettingsPanel: View {
    @EnvironmentObject private var state: AppState
    let compact: Bool
    @State private var pendingOff: SafetySwitch?

    enum SafetySwitch { case internalDrives, systems }

    var body: some View {
        PopupCard(compact: compact, width: 660, height: compact ? 560 : 470) {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "gearshape.fill").foregroundStyle(Palette.accent)
                    Text("Settings").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    CloseButton { state.modal = nil }
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
                Rectangle().fill(Palette.border).frame(height: 1)
                ScrollView {
                    if compact {
                        VStack(alignment: .leading, spacing: 14) { left; right }.padding(16)
                    } else {
                        HStack(alignment: .top, spacing: 14) {
                            VStack(alignment: .leading, spacing: 14) { left }
                            VStack(alignment: .leading, spacing: 14) { right }
                        }
                        .padding(16)
                    }
                }
            }
        }
    }

    @ViewBuilder private var left: some View {
        group("Appearance", "paintbrush") {
            row("Theme") {
                Picker("", selection: binding(\.appearance) { _ in state.applyAppearance() }) {
                    Text("Light").tag("light"); Text("Dark").tag("dark"); Text("Auto").tag("system")
                }.pickerStyle(.segmented).labelsHidden().frame(width: 160)
            }
            row("Temperature") {
                Picker("", selection: binding(\.tempUnit)) { Text("°C").tag("C"); Text("°F").tag("F") }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 90)
            }
            toggle("Compact window", "Small and tall, fits beside other apps.", \.compact)
            toggle("Keep window on top", "Stay visible above other windows.", \.keepOnTop) { _ in state.applyWindowLevel() }
        }
        group("Notifications", "bell") {
            toggle("New device popup", "Show a card when a drive or card is connected.", \.showDevicePopup)
            toggle("Notify when a test finishes", "Only when \(AppInfo.name) is in the background.", \.notifyOnFinish) { on in
                if on { Notifier.requestPermission() }
            }
        }
    }

    @ViewBuilder private var right: some View {
        group("Safety", "lock.shield") {
            safetyToggle("Protect internal drives", "Blocks write tests and erasing on drives inside your Mac.", .internalDrives, \.protectInternal)
            safetyToggle("Protect system & backup drives", "Drives with Windows, Linux, a macOS installation or a Time Machine backup.", .systems, \.protectSystems)
            if let pending = pendingOff { confirmOff(pending) }
            Label("The drive running macOS is always protected.", systemImage: "checkmark.shield.fill")
                .font(.system(size: 11)).foregroundStyle(Palette.good)
        }
        group("Privacy", "hand.raised") {
            toggle("Show serial numbers", "Hidden by default so screenshots don't reveal them.", \.showSerials)
            toggle("Show disk images", "List mounted .dmg files and other virtual disks.", \.showDiskImages) { _ in state.refresh() }
        }
    }

    private func binding<T>(_ kp: ReferenceWritableKeyPath<AppState, T>, after: ((T) -> Void)? = nil) -> Binding<T> {
        Binding(get: { state[keyPath: kp] }, set: { state[keyPath: kp] = $0; after?($0) })
    }

    private func group<Content: View>(_ title: String, _ symbol: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title.uppercased(), systemImage: symbol)
                .font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 12) { content() }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.border))
        }
    }

    private func row<C: View>(_ title: String, @ViewBuilder _ control: () -> C) -> some View {
        HStack { Text(title).font(.system(size: 12.5)); Spacer(); control() }
    }

    private func toggle(_ title: String, _ detail: String, _ kp: ReferenceWritableKeyPath<AppState, Bool>,
                        after: ((Bool) -> Void)? = nil) -> some View {
        Toggle(isOn: binding(kp, after: after)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch).controlSize(.small).tint(Palette.accent)
    }

    /// Turning protection ON is instant; turning it OFF needs a 3-second hold.
    private func safetyToggle(_ title: String, _ detail: String, _ which: SafetySwitch,
                              _ kp: ReferenceWritableKeyPath<AppState, Bool>) -> some View {
        Toggle(isOn: Binding(get: { state[keyPath: kp] && pendingOff != which }, set: { on in
            if on { state[keyPath: kp] = true; withAnimation { pendingOff = nil } } else { withAnimation { pendingOff = which } }
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch).controlSize(.small).tint(Palette.good)
    }


    private func confirmOff(_ which: SafetySwitch) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Turning this off lets \(AppInfo.name) write to and erase \(which == .internalDrives ? "internal drives" : "drives that contain an operating system or backups"). A mistake could destroy data.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11.5)).foregroundStyle(Palette.caution).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Keep Protected") { withAnimation { pendingOff = nil } }.buttonStyle(SecondaryButtonStyle())
                HoldToConfirmButton(title: "Hold to turn off", tint: Palette.caution) {
                    if which == .internalDrives { state.protectInternal = false } else { state.protectSystems = false }
                    withAnimation { pendingOff = nil }
                }
            }
        }
        .padding(10)
        .background(Palette.caution.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

// MARK: - About

struct AboutPanel: View {
    @EnvironmentObject private var state: AppState
    let compact: Bool

    var body: some View {
        PopupCard(compact: compact, width: 420) {
            VStack(spacing: 14) {
                HStack { Spacer(); CloseButton { state.modal = nil } }
                AppMark(size: 64)
                VStack(spacing: 3) {
                    Text(AppInfo.name).font(.system(size: 20, weight: .bold))
                    Text("Version \(AppInfo.version)").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Text("Drive health, fake capacity check, speed test and surface scan for USB drives, SD cards, SSDs and hard drives.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    KeyValueRow(key: "Copyright", value: "© 2026 \(AppInfo.author)")
                    KeyValueRow(key: "License", value: AppInfo.license)
                    KeyValueRow(key: "Source", value: "github.com/\(AppInfo.author)/\(AppInfo.name)")
                    KeyValueRow(key: "Privacy", value: "No internet access, no analytics")
                }
                .padding(.horizontal, 4)
                HStack(spacing: 8) {
                    Link(destination: AppInfo.repoURL) { Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right").frame(maxWidth: .infinity) }
                        .buttonStyle(PrimaryButtonStyle())
                    Link(destination: AppInfo.issuesURL) { Label("Report a Bug", systemImage: "ladybug").frame(maxWidth: .infinity) }
                        .buttonStyle(SecondaryButtonStyle())
                }
                HStack(spacing: 14) {
                    Link("License", destination: AppInfo.licenseURL)
                    Button("Copy Diagnostics") { copyDiagnostics() }.buttonStyle(.link)
                }
                .font(.system(size: 11.5))
                Text("Free for personal and non-commercial use. Selling it or building paid products from it isn't allowed.")
                    .font(.system(size: 10.5)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(18)
        }
    }

    /// System and drive summary for bug reports (no serial numbers).
    private func copyDiagnostics() {
        var info = utsname()
        uname(&info)
        let machine = withUnsafeBytes(of: &info.machine) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        var model = [CChar](repeating: 0, count: 256)
        var len = model.count
        sysctlbyname("hw.model", &model, &len, nil, 0)
        var lines = [
            "\(AppInfo.name) \(AppInfo.version)",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Mac: \(String(cString: model)) (\(machine))",
        ]
        for d in state.drives {
            let r = state.reports[d.id]
            lines.append("- \(d.bsdName): \(d.displayName), \(ByteFormat.string(d.sizeBytes)), \(d.bus.label), \(d.isInternal ? "internal" : "external"), writable media: \(d.isMediaWritable), SMART: \(d.isNVMeSMARTCapable ? "NVMe" : d.isATASMARTCapable ? "ATA" : "none"), health: \(r?.status.rawValue ?? "?"), volumes: \(d.volumes.map { "\($0.fileSystem)\($0.isReadOnly ? " ro" : "")" }.joined(separator: ","))")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        state.show(Toast(kind: .info("Diagnostics copied. Paste them into your bug report.", "doc.on.doc.fill", Palette.accent)), for: 3)
    }
}

// MARK: - Hidden

struct SecretPanel: View {
    @EnvironmentObject private var state: AppState
    @State private var appear = false
    private static let line = String(decoding: [73, 32, 119, 97, 115, 32, 104, 101, 114, 101, 46] as [UInt8], as: UTF8.self)

    var body: some View {
        VStack(spacing: 16) {
            AppMark(size: 54)
                .rotationEffect(.degrees(appear ? 0 : -12))
                .scaleEffect(appear ? 1 : 0.7)
            Text(Self.line)
                .font(.system(size: 26, weight: .semibold, design: .serif)).italic()
            Text("Built by hand, tested on real drives,\nmade so you can trust yours.")
                .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text("est. 2026").font(.system(size: 10.5, weight: .medium)).tracking(2).foregroundStyle(Palette.accent)
            Button("Close") { state.modal = nil }.buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.cancelAction)
        }
        .padding(28)
        .frame(width: 320)
        .background(Palette.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.accent.opacity(0.4)))
        .shadow(color: Palette.accent.opacity(0.25), radius: 30)
        .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.6)) { appear = true } }
    }
}
