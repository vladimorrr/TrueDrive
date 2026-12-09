// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import DriveCore
import SwiftUI

struct SpeedView: View {
    @EnvironmentObject private var state: AppState
    let drive: DriveInfo
    let compact: Bool
    @ObservedObject var job: BenchJob
    @AppStorage("benchSize") private var size: Int = 1 << 30
    @State private var volumeID: String?

    private var volumes: [VolumeInfo] { drive.writableVolumes }
    private var volume: VolumeInfo? { volumes.first { $0.id == volumeID } ?? volumes.first }
    private var isThisDrive: Bool { job.driveID == drive.id }
    private var canWrite: Bool { state.canWrite(drive) && !volumes.isEmpty }
    /// Volume for the read-only test (any mounted volume, including the macOS one).
    private var readVolume: VolumeInfo? { drive.volumes.first(where: \.isBoot) ?? drive.volumes.first }

    var body: some View {
        LiveActivityCard(drive: drive, compact: compact)
        if drive.isSlowLink, let link = drive.linkSpeedLabel {
            NoticeBanner(symbol: "cable.connector", text: "Connected at \(link), so transfers top out around 35–40 MB/s. If this drive supports USB 3 or USB-C, plug it straight into a fast port (not a hub or USB 2 adapter) for full speed.", tint: Palette.caution)
        }
        if !canWrite {
            if let v = readVolume {
                readOnlyCard(v)
            } else {
                WriteUnavailableBanner(drive: drive)
            }
        }
        tiles
        if job.isRunning && isThisDrive {
            Card {
                SectionLabel("Live · \(job.current?.title ?? "Preparing")")
                LiveMonitor(startedAt: job.startedAt, secondsLeft: nil, speed: job.liveSpeed, history: job.history,
                            temperatures: state.temperatures[drive.id] ?? [], compact: compact)
                Button { job.cancel() } label: { Label("Stop", systemImage: "stop.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
        if let e = job.error, isThisDrive { NoticeBanner(symbol: "xmark.octagon.fill", text: e, tint: Palette.bad) }
        if canWrite, let v = volume { controls(v) }
    }

    private func readOnlyCard(_ v: VolumeInfo) -> some View {
        Card {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "lock.shield").foregroundStyle(Palette.accent).font(.system(size: 16))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Protected drive: read-only test").font(.system(size: 13, weight: .semibold))
                    Text("\(state.writeBlock(drive) ?? "") The read test measures read speed from files already on the drive and never writes anything.")
                        .font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !(job.isRunning && isThisDrive) {
                Button { job.start(drive: drive, volume: v, size: 1 << 30, readOnly: true) } label: {
                    Label("Run Read Test", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(state.isBusy)
            }
        }
    }

    private var tiles: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
            ForEach([BenchKind.seqRead, .seqWrite, .rndRead, .rndWrite], id: \.self) { tile($0) }
        }
    }

    private func tile(_ k: BenchKind) -> some View {
        let r = isThisDrive ? job.results[k] : nil
        let active = job.isRunning && isThisDrive && job.current == k
        let value = r?.bytesPerSecond ?? (active ? job.liveSpeed : 0)
        let isWrite = k == .seqWrite || k == .rndWrite
        let caption: String = {
            if let r, r.partial { return "Stopped early · best speed reached" }
            if let iops = r?.iops { return "\(Int(iops).formatted()) IOPS" }
            if isWrite && !canWrite { return "Not tested (protected)" }
            return k == .seqRead || k == .seqWrite ? "8 MiB blocks" : "4 KiB blocks, QD1"
        }()
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(k.short).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(active ? Palette.accent : .secondary)
                Spacer()
                if active { ProgressView().controlSize(.mini) }
            }
            Text(value > 0 ? ByteFormat.speed(value) : "—")
                .font(.rounded(compact ? 20 : 26, .bold)).monospacedDigit()
                .foregroundStyle(r == nil && !active ? Color.secondary : Color.primary)
                .contentTransition(.numericText())
            Text(caption).font(.system(size: 10.5)).foregroundStyle(r?.partial == true ? Palette.caution : .secondary)
            if active { ProgressBar(value: job.fraction) }
        }
        .padding(compact ? 11 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(active ? Palette.accentSoft : Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(active ? Palette.accent.opacity(0.5) : Palette.border))
        .opacity(isWrite && !canWrite ? 0.6 : 1)
    }

    private func controls(_ v: VolumeInfo) -> some View {
        Card {
            if volumes.count > 1 {
                Picker("Volume", selection: Binding(get: { v.id }, set: { volumeID = $0 })) {
                    ForEach(volumes) { Text($0.name).tag($0.id) }
                }.pickerStyle(.menu)
            }
            HStack {
                Text("Test size").font(.system(size: 12)).foregroundStyle(.secondary)
                Picker("", selection: $size) {
                    Text("256 MB").tag(256 << 20)
                    Text("1 GB").tag(1 << 30)
                    Text("4 GB").tag(4 << 30)
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 240)
                .disabled(job.isRunning)
            }
            if job.isRunning {
                if !isThisDrive { BusyElsewhereBanner() }
            } else {
                Button { job.start(drive: drive, volume: v, size: Int64(size)) } label: {
                    Label(job.results.isEmpty || !isThisDrive ? "Start Speed Test" : "Run Again", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(state.isBusy || v.freeBytes < Int64(size) + (64 << 20))
                if v.freeBytes < Int64(size) + (64 << 20) {
                    Text("Not enough free space for this test size.").font(.system(size: 11)).foregroundStyle(Palette.caution)
                }
            }
            Text("Uses a temporary file on \u{201C}\(v.name)\u{201D} (deleted afterwards) and bypasses the Mac's cache, so results show the drive's real speed. Short tests show burst speed; cheap flash often slows down a lot during long writes (Fake Check shows the sustained speed). The port, cable, hub or card reader can also limit speed.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// What macOS is reading from and writing to this drive right now (read-only, no test needed).
struct LiveActivityCard: View {
    @EnvironmentObject private var state: AppState
    let drive: DriveInfo
    let compact: Bool

    var body: some View {
        let a = state.activity[drive.bsdName] ?? IOActivity()
        Card {
            HStack {
                SectionLabel("Live activity")
                Spacer()
                Text("What macOS is doing with this drive right now").font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack(spacing: 14) {
                metric("Read", a.readNow, a.read, Palette.accent)
                metric("Write", a.writeNow, a.write, Palette.good)
            }
        }
    }

    private func metric(_ title: String, _ now: Double, _ series: [Double], _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Circle().fill(tint).frame(width: 7, height: 7)
                Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Text(now >= 1000 ? ByteFormat.speed(now) : "Idle").font(.rounded(13)).monospacedDigit()
            }
            Group {
                if series.count > 1 && (series.max() ?? 0) > 0 { Sparkline(values: series, color: tint) }
                else { Rectangle().fill(Palette.track).frame(height: 1).frame(maxHeight: .infinity, alignment: .bottom) }
            }
            .frame(height: compact ? 24 : 30)
        }
        .frame(maxWidth: .infinity)
    }
}
