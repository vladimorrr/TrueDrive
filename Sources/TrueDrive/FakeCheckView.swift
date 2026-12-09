// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import DriveCore
import SwiftUI

struct FakeCheckView: View {
    @EnvironmentObject private var state: AppState
    let drive: DriveInfo
    let compact: Bool
    @ObservedObject var job: CapacityJob
    @State private var volumeID: String?
    @State private var keepFiles = false

    private var volumes: [VolumeInfo] { drive.writableVolumes }
    private var volume: VolumeInfo? { volumes.first { $0.id == volumeID } ?? volumes.first }
    private var isThisDrive: Bool { job.driveID == drive.id }

    var body: some View {
        intro
        if job.isRunning && isThisDrive {
            running
        } else if !job.isRunning, isThisDrive, case .finished(let r) = job.state {
            ResultCard(result: r, compact: compact, onFix: canFix(r) ? { state.modal = .fix(drive, r) } : nil) { job.reset() }
        } else {
            if case .failed(let msg) = job.state, isThisDrive {
                NoticeBanner(symbol: "xmark.octagon.fill", text: "The test stopped: \(msg)", tint: Palette.bad)
            }
            if case .cancelled = job.state, isThisDrive {
                NoticeBanner(symbol: "stop.circle", text: "Test stopped. Test files were removed.")
            }
            setup
        }
    }

    private func canFix(_ r: CapacityResult) -> Bool {
        r.verdict == .fake && r.safeFixBytes >= 64 << 20 && state.canWrite(drive)
    }

    private var intro: some View {
        Card {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "checkmark.shield").font(.system(size: 20)).foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Is this drive really as big as it says?").font(.system(size: 14, weight: .semibold))
                    Text("Fake Check fills the free space with unique test data, reads every byte back and checks it. Counterfeit USB sticks and SD cards fail because they can't store what they advertise. Test files are deleted when done.")
                        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: Setup

    @ViewBuilder private var setup: some View {
        if !state.canWrite(drive) || volumes.isEmpty {
            WriteUnavailableBanner(drive: drive)
        } else if let v = volume {
            if job.isRunning { BusyElsewhereBanner() }
            leftovers(v)
            Card {
                if volumes.count > 1 {
                    Picker("Volume", selection: Binding(get: { v.id }, set: { volumeID = $0 })) {
                        ForEach(volumes) { Text("\($0.name) (\($0.fileSystem))").tag($0.id) }
                    }
                    .pickerStyle(.menu)
                }
                let cols = compact ? 2 : 4
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: cols), alignment: .leading, spacing: 10) {
                    fact("Advertised", ByteFormat.string(v.totalBytes))
                    fact("Free (will be tested)", ByteFormat.string(v.freeBytes))
                    fact("Already used", ByteFormat.string(max(0, v.totalBytes - v.freeBytes)))
                    fact("File system", v.fileSystem)
                }
                Text("Takes about \(estimate(v.freeBytes)) (estimated for a typical USB stick; fast drives finish sooner). Your Mac stays awake while it runs.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Toggle("Keep test files afterwards (to verify again after unplugging)", isOn: $keepFiles)
                    .toggleStyle(.checkbox).font(.system(size: 11.5))
            }
            let summary = state.volumeSummaries[v.mountPath]
            let userItems = summary?.userItems ?? []
            if summary == nil {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Checking the drive's contents…").font(.system(size: 12)).foregroundStyle(.secondary) }
            } else if !userItems.isEmpty {
                NoticeBanner(symbol: "exclamationmark.triangle.fill", text: riskText(userItems, v), tint: Palette.caution)
                HoldToConfirmButton(title: "Hold 3 seconds to start anyway") { start(v) }
                    .disabled(job.isRunning || state.deletingLeftovers.contains(v.mountPath))
                    .opacity(job.isRunning ? 0.5 : 1)
            } else {
                Button { start(v) } label: { Label("Start Fake Check", systemImage: "play.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(job.isRunning || v.freeBytes < 16 << 20 || state.deletingLeftovers.contains(v.mountPath))
            }
        }
    }

    private func riskText(_ items: [String], _ v: VolumeInfo) -> String {
        let shown = items.prefix(3).map { "\u{201C}\($0)\u{201D}" }.joined(separator: ", ")
        return "\u{201C}\(v.name)\u{201D} already has files on it (\(shown)\(items.count > 3 ? "…" : "")). The test only writes to free space, but if this drive is fake its controller can secretly overwrite existing files once its real capacity runs out. Back up these files first, or test an empty drive."
    }

    private func fact(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.system(size: 10.5)).foregroundStyle(.secondary)
            Text(v).font(.rounded(14)).monospacedDigit()
        }
    }

    private func estimate(_ bytes: Int64) -> String {
        // Typical USB 3 stick: ~30 MB/s write, ~90 MB/s read.
        ByteFormat.duration(Double(bytes) / 30e6 + Double(bytes) / 90e6)
    }

    @ViewBuilder private func leftovers(_ v: VolumeInfo) -> some View {
        let deleting = state.deletingLeftovers.contains(v.mountPath)
        if !job.isRunning, let summary = state.volumeSummaries[v.mountPath], summary.hasLeftovers || deleting {
            Card {
                Label(deleting ? "Deleting test files from \u{201C}\(v.name)\u{201D}…" : "Test files from an earlier run were found on \u{201C}\(v.name)\u{201D}.",
                      systemImage: deleting ? "trash" : "doc.badge.clock")
                    .font(.system(size: 12, weight: .medium))
                if deleting {
                    ProgressView().progressViewStyle(.linear)
                    Text("Large test files can take a moment to delete on slow drives.").font(.system(size: 11)).foregroundStyle(.secondary)
                } else {
                    HStack {
                        if summary.leftoversComplete {
                            Button("Verify Them") { job.start(drive: drive, volume: v, keepFiles: false, verifyOnly: true) }
                                .buttonStyle(PrimaryButtonStyle())
                        }
                        Button("Delete Test Files") { state.deleteLeftovers(v) }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                }
            }
        }
    }

    private func start(_ v: VolumeInfo) {
        job.start(drive: drive, volume: v, keepFiles: keepFiles)
    }

    // MARK: Running

    private var running: some View {
        let p = job.progress
        let writing = (p?.phase ?? .writing) == .writing
        return Card {
            HStack {
                Text(writing ? "Step 1 of 2 · Writing test data" : "Step 2 of 2 · Verifying every block")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(String(format: "%.1f%%", (p?.fraction ?? 0) * 100)).font(.rounded(13)).monospacedDigit()
            }
            ProgressBar(value: p?.fraction ?? 0)
            HStack {
                Text("\(ByteFormat.string(p?.bytesDone ?? 0)) of \(ByteFormat.string(p?.bytesTotal ?? 0))")
                Spacer()
                if !writing, let p {
                    Label(ByteFormat.string(p.okBytes) + " OK", systemImage: "checkmark.circle.fill").foregroundStyle(Palette.good)
                    if p.badBytes > 0 {
                        Label(ByteFormat.string(p.badBytes) + " bad", systemImage: "xmark.circle.fill").foregroundStyle(Palette.bad)
                    }
                }
            }
            .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
            Divider()
            LiveMonitor(startedAt: job.startedAt, secondsLeft: secondsLeft, speed: p?.bytesPerSecond ?? 0,
                        history: job.history, temperatures: state.temperatures[drive.id] ?? [], compact: compact)
            Button(role: .destructive) { job.cancel() } label: { Label("Stop Test", systemImage: "stop.fill").frame(maxWidth: .infinity) }
                .buttonStyle(SecondaryButtonStyle())
        }
    }

    /// Time left for both steps: the rest of writing, plus reading everything back
    /// (assumed ~1.5× faster than writing until verification starts).
    private var secondsLeft: Double? {
        guard let p = job.progress, p.bytesPerSecond > 0 else { return nil }
        if p.phase == .verifying { return p.secondsRemaining }
        return p.secondsRemaining + Double(p.bytesTotal) / (p.bytesPerSecond * 1.5)
    }
}

private struct ResultCard: View {
    let result: CapacityResult
    let compact: Bool
    var onFix: (() -> Void)?
    let onDone: () -> Void

    var body: some View {
        let (color, symbol, title, text) = presentation
        Card(padding: 18) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(color)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 20, weight: .heavy)).tracking(1).foregroundStyle(color)
                    Text(text).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            VStack(spacing: 0) {
                KeyValueRow(key: "Advertised capacity", value: ByteFormat.string(result.advertisedBytes, digits: 2))
                KeyValueRow(key: "Tested (free space)", value: ByteFormat.string(result.testedBytes, digits: 2))
                KeyValueRow(key: "Verified OK", value: ByteFormat.string(result.okBytes, digits: 2))
                if result.corruptBytes > 0 { KeyValueRow(key: "Corrupted", value: ByteFormat.string(result.corruptBytes, digits: 2)) }
                if result.aliasedBytes > 0 { KeyValueRow(key: "Overwritten (wrap-around)", value: ByteFormat.string(result.aliasedBytes, digits: 2)) }
                if result.unreadableBytes > 0 { KeyValueRow(key: "Unreadable", value: ByteFormat.string(result.unreadableBytes, digits: 2)) }
                if let f = result.firstBadOffset { KeyValueRow(key: "First error after", value: ByteFormat.string(f, digits: 2) + " written") }
                if result.verdict != .genuine { KeyValueRow(key: "Real usable capacity (est.)", value: "≈ " + ByteFormat.string(result.estimatedRealBytes, digits: 2)) }
                KeyValueRow(key: "Average write speed", value: ByteFormat.speed(result.writeBytesPerSecond))
                KeyValueRow(key: "Average read speed", value: ByteFormat.speed(result.readBytesPerSecond))
                if let e = result.writeError { KeyValueRow(key: "Write problem", value: e) }
            }
            HStack {
                if let onFix {
                    Button(action: onFix) { Label("Fix Drive (Shrink to Real Size)…", systemImage: "wrench.and.screwdriver.fill") }
                        .buttonStyle(PrimaryButtonStyle(tint: Palette.bad))
                }
                Button("Done", action: onDone).buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private var presentation: (Color, String, String, String) {
        switch result.verdict {
        case .genuine:
            return (Palette.good, "checkmark.seal.fill", "GENUINE",
                    "All \(ByteFormat.string(result.testedBytes)) of free space stored and read back perfectly.")
        case .fake:
            return (Palette.bad, "xmark.seal.fill", "FAKE CAPACITY",
                    "This drive can only really hold about \(ByteFormat.string(result.estimatedRealBytes)) of its advertised \(ByteFormat.string(result.advertisedBytes)). Data beyond that is lost.")
        case .damaged:
            return (Palette.caution, "exclamationmark.triangle.fill", "ERRORS FOUND",
                    "\(ByteFormat.string(result.badBytes)) did not read back correctly. Don't trust this drive with important files.")
        case .inconclusive:
            return (Palette.unknown, "questionmark.circle.fill", "NOT ENOUGH SPACE",
                    "There wasn't enough free space to test. Free up space or test an empty drive.")
        }
    }
}
