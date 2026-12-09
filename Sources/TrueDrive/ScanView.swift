// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import DriveCore
import SwiftUI

struct ScanView: View {
    @EnvironmentObject private var state: AppState
    let drive: DriveInfo
    let compact: Bool
    @ObservedObject var job: ScanJob
    @State private var showSectors = false

    private var isThisDrive: Bool { job.driveID == drive.id }
    private var snap: ScanSnapshot? { isThisDrive ? job.snapshot : nil }

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "square.grid.3x3.fill").font(.system(size: 18)).foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Find bad or slow areas").font(.system(size: 14, weight: .semibold))
                    Text("Reads every sector of the whole drive once and maps anything unreadable or unusually slow. Read-only: nothing is written or changed. macOS asks for your password once to allow direct read access.")
                        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        Card {
            HStack {
                SectionLabel("Surface map")
                Spacer()
                if let s = snap {
                    Text(String(format: "%.1f%%", s.fraction * 100)).font(.rounded(12)).monospacedDigit()
                }
            }
            BlockMap(cells: snap?.cells ?? Array(repeating: 0, count: ScanJob.cellCount)).frame(height: compact ? 150 : 170)
            Legend()
        }
        if let s = snap { results(s) }
        if job.isRunning && isThisDrive, let s = snap {
            Card {
                LiveMonitor(startedAt: job.startedAt,
                            secondsLeft: s.bytesPerSecond > 0 ? Double(s.totalBytes - s.doneBytes) / s.bytesPerSecond : nil,
                            speed: s.bytesPerSecond, history: job.history,
                            temperatures: state.temperatures[drive.id] ?? [], compact: compact)
            }
        }
        if let e = job.error, isThisDrive, !job.isRunning {
            NoticeBanner(symbol: "exclamationmark.triangle.fill", text: e, tint: Palette.caution)
        }
        controls
    }

    private func results(_ s: ScanSnapshot) -> some View {
        Card {
            let cols = compact ? 2 : 4
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: cols), alignment: .leading, spacing: 10) {
                fact("Scanned", "\(ByteFormat.string(s.doneBytes)) / \(ByteFormat.string(s.totalBytes))")
                fact("Unreadable sectors", s.badSectorCount.formatted(), s.badSectorCount > 0 ? Palette.bad : nil)
                fact("Slow areas", s.slowCount.formatted(), s.slowCount > 0 ? Palette.slow : nil)
                fact("Very slow areas", s.verySlowCount.formatted(), s.verySlowCount > 0 ? Palette.verySlow : nil)
            }
            if s.finished && !s.cancelled && s.error == nil {
                let clean = s.badSectorCount == 0
                Label(clean ? "No unreadable sectors found." : "\(s.badSectorCount) unreadable sectors. Copy important data off this drive.",
                      systemImage: clean ? "checkmark.seal.fill" : "xmark.octagon.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(clean ? Palette.good : Palette.bad)
                if clean && s.verySlowCount > 0 {
                    Text("Some areas were very slow to read. On older drives this can be an early sign of wear.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            if !s.badSectors.isEmpty {
                DisclosureGroup("Unreadable sector list (LBA, \(s.sectorSize)-byte sectors)", isExpanded: $showSectors) {
                    Text(s.badSectors.map(String.init).joined(separator: ", "))
                        .font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.system(size: 11.5))
            }
        }
    }

    private func fact(_ k: String, _ v: String, _ tint: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.system(size: 10.5)).foregroundStyle(.secondary)
            Text(v).font(.rounded(14)).monospacedDigit().foregroundStyle(tint ?? .primary).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    @ViewBuilder private var controls: some View {
        if job.isRunning {
            if isThisDrive {
                Button { job.cancel() } label: { Label("Stop Scan", systemImage: "stop.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(SecondaryButtonStyle())
            } else { BusyElsewhereBanner() }
        } else {
            Button { job.start(drive: drive) } label: {
                Label("Start Surface Scan", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(state.isBusy)
            Text("Reading \(ByteFormat.string(drive.sizeBytes)) takes about \(ByteFormat.duration(Double(drive.sizeBytes) / estimatedSpeed)) at typical speed for this kind of drive.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private var estimatedSpeed: Double {
        switch drive.bus {
        case .appleFabric, .pcie, .thunderbolt: return 2_000e6
        case .sata: return drive.isSolidState == false ? 150e6 : 500e6
        case .sdCard: return 80e6
        case .usb: return drive.isRemovableMedia ? 60e6 : 300e6
        default: return 100e6
        }
    }
}

private struct BlockMap: View {
    let cells: [UInt8]
    var body: some View {
        Canvas { ctx, size in
            let n = cells.count
            guard n > 0 else { return }
            // Pick the column count that best fills the area with square cells.
            let aspect = size.width / size.height
            let cols = max(1, Int((Double(n) * aspect).squareRoot().rounded()))
            let rows = Int(ceil(Double(n) / Double(cols)))
            let cw = size.width / CGFloat(cols), ch = size.height / CGFloat(rows)
            let gap: CGFloat = min(cw, ch) > 8 ? 1.5 : 1
            for i in 0..<n {
                let r = CGRect(x: CGFloat(i % cols) * cw, y: CGFloat(i / cols) * ch, width: cw - gap, height: ch - gap)
                ctx.fill(Path(roundedRect: r, cornerRadius: min(2, cw / 4)), with: .color(Self.color(cells[i])))
            }
        }
    }
    static func color(_ v: UInt8) -> Color {
        switch v {
        case 1: return Palette.good.opacity(0.8)
        case 2: return Palette.slow
        case 3: return Palette.verySlow
        case 4: return Palette.bad
        default: return Palette.track
        }
    }
}

private struct Legend: View {
    var body: some View {
        HStack(spacing: 12) {
            item(1, "Good"); item(2, "Slow"); item(3, "Very slow"); item(4, "Unreadable"); item(0, "Not scanned")
        }
        .font(.system(size: 10.5)).foregroundStyle(.secondary)
    }
    private func item(_ v: UInt8, _ t: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(BlockMap.color(v)).frame(width: 9, height: 9)
            Text(t).lineLimit(1)
        }
    }
}
