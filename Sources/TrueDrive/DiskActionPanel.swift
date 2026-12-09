// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import DriveCore
import SwiftUI

@MainActor
final class DiskOpJob: ObservableObject {
    enum Phase { case idle, running, done, failed(String) }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var log: [String] = []

    var isRunning: Bool { if case .running = phase { return true }; return false }

    func run(_ work: @escaping (@escaping (String) -> Void) throws -> Void) {
        guard !isRunning else { return }
        phase = .running
        log = []
        DispatchQueue.global(qos: .userInitiated).async {
            let emit: (String) -> Void = { line in DispatchQueue.main.async { [weak self] in self?.log.append(line) } }
            do {
                try work(emit)
                DispatchQueue.main.async { [weak self] in self?.phase = .done }
            } catch {
                DispatchQueue.main.async { [weak self] in self?.phase = .failed(error.localizedDescription) }
            }
        }
    }
}

/// In-window panel for "Erase / Format" and "Fix fake drive".
/// Two steps (options → confirm) and a 3-second hold before anything happens.
struct DiskActionPanel: View {
    @EnvironmentObject private var state: AppState
    let drive: DriveInfo
    let fixResult: CapacityResult?
    let compact: Bool

    @StateObject private var job = DiskOpJob()
    @State private var confirming = false
    @State private var name: String
    @State private var fs: FileSystemChoice
    @State private var scheme: PartitionScheme

    init(drive: DriveInfo, fix: CapacityResult?, compact: Bool) {
        self.drive = drive
        self.fixResult = fix
        self.compact = compact
        let bytes = fix?.safeFixBytes ?? drive.sizeBytes
        let fs = DiskFormatter.recommendedFileSystem(forBytes: bytes)
        _fs = State(initialValue: fs)
        _scheme = State(initialValue: DiskFormatter.recommendedScheme(for: fs, drive: drive))
        _name = State(initialValue: DiskFormatter.suggestedName(for: drive, fs: fs))
    }

    private var isFix: Bool { fixResult != nil }
    private var finalName: String { DiskFormatter.sanitizeName(name, for: fs) }
    private var block: String? { state.writeBlock(drive) }
    private var choices: [FileSystemChoice] { isFix ? [.fat32, .exfat] : FileSystemChoice.allCases }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            switch job.phase {
            case .idle: confirming ? AnyView(confirmStep) : AnyView(optionsStep)
            case .running: AnyView(runningView)
            case .done: AnyView(doneView)
            case .failed(let msg): AnyView(failedView(msg))
            }
        }
        .padding(18)
        .frame(maxWidth: compact ? .infinity : 460)
        .background(Palette.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.border))
        .shadow(color: .black.opacity(0.2), radius: 30, y: 10)
        .padding(compact ? 10 : 24)
        .animation(.easeOut(duration: 0.18), value: confirming)
    }

    // MARK: Pieces

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: isFix ? "wrench.and.screwdriver.fill" : "eraser.fill")
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(isFix ? Palette.accent : Palette.bad)
                .frame(width: 34, height: 34)
                .background((isFix ? Palette.accent : Palette.bad).opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(isFix ? "Fix Fake Drive" : "Erase / Format").font(.system(size: 15, weight: .semibold))
                Text("\(drive.displayName) · \(ByteFormat.string(drive.sizeBytes)) · \(drive.bus.label)")
                    .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if !job.isRunning {
                Button { state.modal = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                        .frame(width: 22, height: 22).background(Palette.track, in: Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
        }
    }

    private var optionsStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let block {
                NoticeBanner(symbol: "lock.fill", text: block)
            }
            if let r = fixResult {
                Text("Fake Check showed this drive only really stores about \(ByteFormat.string(r.estimatedRealBytes)). Fixing creates one partition that only uses the real, working part, so files can't silently disappear. The rest is left unused.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    fact("Advertised", ByteFormat.string(drive.sizeBytes))
                    fact("Verified real", "≈ " + ByteFormat.string(r.estimatedRealBytes))
                    fact("New size", ByteFormat.string(r.safeFixBytes), Palette.accent)
                }
                Text("New size includes a 5% safety margin. Takes a few seconds.")
                    .font(.system(size: 10.5)).foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("Name").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
                TextField("Name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: name) { n in if n.count > 40 { name = String(n.prefix(40)) } }
                if finalName != name {
                    Text("Will be named \u{201C}\(finalName)\u{201D} (\(fs.title) allows \(fs.maxNameLength) characters: letters, numbers, - and _)")
                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Format").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
                ForEach(choices) { c in fsOption(c) }
            }

            if drive.isCardMedia {
                Label("Photographers: after formatting here, format the card once more in your camera so it sets up its own folders.",
                      systemImage: "camera")
                    .font(.system(size: 10.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !isFix {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Partition scheme").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
                    Picker("", selection: $scheme) {
                        ForEach(PartitionScheme.allCases) { p in
                            Text(p == DiskFormatter.recommendedScheme(for: fs, drive: drive) ? "\(p.title) ✓" : p.title).tag(p)
                        }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    .disabled(fs.needsGUID)
                    Text(fs.needsGUID ? "APFS always uses GUID Partition Map." : scheme.detail)
                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
            }

            HStack {
                Spacer()
                Button("Cancel") { state.modal = nil }.buttonStyle(SecondaryButtonStyle())
                Button("Continue") { confirming = true }
                    .buttonStyle(PrimaryButtonStyle(tint: isFix ? Palette.accent : Palette.bad))
                    .disabled(block != nil || state.isBusy)
            }
        }
    }

    private func fsOption(_ c: FileSystemChoice) -> some View {
        let on = fs == c
        let recommended = c == DiskFormatter.recommendedFileSystem(forBytes: fixResult?.safeFixBytes ?? drive.sizeBytes)
        return Button {
            fs = c
            scheme = DiskFormatter.recommendedScheme(for: c, drive: drive)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(on ? Palette.accent : Color.secondary).font(.system(size: 13))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(c.title).font(.system(size: 12.5, weight: .semibold))
                        if recommended { Chip("Recommended", tint: Palette.accent) }
                    }
                    Text(c.detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .background(on ? Palette.accentSoft : Palette.card, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(on ? Palette.accent.opacity(0.5) : Palette.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var confirmStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Everything on this drive will be permanently erased", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.bad)
                if drive.volumes.isEmpty {
                    Text("No volumes are mounted, but any data on the drive will be lost.").font(.system(size: 12))
                }
                ForEach(drive.volumes) { v in
                    let items = Array((state.volumeSummaries[v.mountPath]?.userItems ?? []).prefix(3))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\u{201C}\(v.name)\u{201D} — \(ByteFormat.string(max(0, v.totalBytes - v.freeBytes))) used of \(ByteFormat.string(v.totalBytes))")
                            .font(.system(size: 12, weight: .medium))
                        Text(state.volumeSummaries[v.mountPath] == nil ? "Checking contents…"
                             : items.isEmpty ? "Looks empty" : "Contains " + items.map { "\u{201C}\($0)\u{201D}" }.joined(separator: ", ") + "…")
                            .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Text("This can't be undone.").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.bad.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 0) {
                KeyValueRow(key: "Drive", value: "\(drive.displayName) (/dev/\(drive.bsdName))")
                KeyValueRow(key: "New name", value: finalName)
                KeyValueRow(key: "Format", value: fs.title)
                KeyValueRow(key: "Scheme", value: isFix ? PartitionScheme.mbr.title : (fs.needsGUID ? PartitionScheme.gpt : scheme).title)
                KeyValueRow(key: "Size", value: ByteFormat.string(fixResult?.safeFixBytes ?? drive.sizeBytes))
            }

            HStack(spacing: 8) {
                Button("Back") { confirming = false }.buttonStyle(SecondaryButtonStyle())
                HoldToConfirmButton(title: isFix ? "Hold to Fix Drive" : "Hold to Erase", tint: Palette.bad, symbol: "hand.raised") { start() }
                    .disabled(block != nil || state.isBusy)
            }
        }
    }

    private var runningView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(isFix ? "Repartitioning…" : "Erasing…").font(.system(size: 13, weight: .semibold))
            }
            logView
            Text("Don't unplug the drive.").font(.system(size: 11)).foregroundStyle(Palette.caution)
        }
    }

    private var logView: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(job.log.suffix(7).enumerated()), id: \.offset) { _, line in
                Text(line).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private var doneView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(isFix ? "Fixed. \u{201C}\(finalName)\u{201D} now uses only the real \(ByteFormat.string(fixResult?.safeFixBytes ?? 0))."
                        : "Done. \u{201C}\(finalName)\u{201D} is ready (\(fs.title)).",
                  systemImage: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.good)
            if isFix {
                Text("Run Fake Check again to confirm the drive now stores everything correctly.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Close") { state.modal = nil }.buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Run Fake Check") { state.modal = nil; state.capacity.reset(); state.select(drive, tool: .fakeCheck) }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
    }

    private func failedView(_ msg: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(msg, systemImage: "xmark.octagon.fill")
                .font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.bad).fixedSize(horizontal: false, vertical: true)
            if !job.log.isEmpty { logView }
            Text("If a file on the drive is open in another app, close it and try again.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Close") { state.modal = nil }.buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.cancelAction)
            }
        }
    }

    private func fact(_ k: String, _ v: String, _ tint: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.system(size: 10.5)).foregroundStyle(.secondary)
            Text(v).font(.rounded(14)).monospacedDigit().foregroundStyle(tint ?? .primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func start() {
        let drive = self.drive, fs = self.fs, scheme = self.scheme, name = finalName, policy = state.policy
        let fix = fixResult
        job.run { emit in
            if let fix {
                try DiskFormatter.shrink(drive, toBytes: fix.safeFixBytes, fileSystem: fs, name: name, policy: policy, output: emit)
            } else {
                try DiskFormatter.erase(drive, fileSystem: fs, scheme: scheme, name: name, policy: policy, output: emit)
            }
        }
        // Refresh once the job ends.
        Task { @MainActor in
            while job.isRunning { try? await Task.sleep(nanoseconds: 300_000_000) }
            if case .done = job.phase {
                if fix != nil { state.fakeResults[drive.key] = nil }
                state.reports[drive.id] = nil
                state.refresh()
                state.announce(fix != nil ? "\(drive.displayName) was fixed" : "\(drive.displayName) was erased",
                               "Formatted as \(fs.title) \u{201C}\(name)\u{201D}.", symbol: "checkmark.circle.fill", tint: Palette.good)
            }
        }
    }
}
