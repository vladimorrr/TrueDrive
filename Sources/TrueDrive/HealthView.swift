// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import DriveCore
import SwiftUI

struct HealthView: View {
    @EnvironmentObject private var state: AppState
    let drive: DriveInfo
    let compact: Bool
    @State private var showDetails = false

    private var report: HealthReport? { state.reports[drive.id] }

    var body: some View {
        if let r = report {
            summary(r)
            if r.source == .none || r.source == .diskutil { testsCard }
            stats(r)
            if !r.factors.isEmpty { assessment(r) }
            info(r)
            details(r)
        } else {
            Card { HStack { ProgressView().controlSize(.small); Text("Reading drive health…").foregroundStyle(.secondary) } }
        }
    }

    // MARK: Summary

    /// Status shown in the ring: SMART when available, otherwise the drive's test results.
    private func effectiveStatus(_ r: HealthReport) -> HealthStatus {
        r.status == .unknown ? (state.history[drive.key]?.status ?? .unknown) : r.status
    }

    private var fromTests: Bool {
        guard let r = report else { return false }
        return r.status == .unknown && effectiveStatus(r) != .unknown
    }

    private func summary(_ r: HealthReport) -> some View {
        let st = effectiveStatus(r)
        let gauge = RingGauge(value: r.score.map { Double($0) / 100 } ?? (st == .unknown ? nil : 1),
                              color: st.color,
                              centerTop: r.score.map { "\($0)%" } ?? (st == .good ? "OK" : st == .unknown ? "—" : "!"),
                              centerBottom: st == .unknown ? "NO DATA" : st.rawValue,
                              size: compact ? 150 : 168)
        return Card(padding: 18) {
            if compact {
                VStack(spacing: 14) {
                    gauge.frame(maxWidth: .infinity)
                    headline(r)
                }
            } else {
                HStack(alignment: .center, spacing: 26) {
                    gauge
                    headline(r)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func headline(_ r: HealthReport) -> some View {
        VStack(alignment: compact ? .center : .leading, spacing: 8) {
            Text(fromTests ? testsHeadline(effectiveStatus(r)) : (r.headline ?? title(r.status))).font(.system(size: compact ? 16 : 19, weight: .semibold))
                .multilineTextAlignment(compact ? .center : .leading)
            Text(subtitle(r)).font(.system(size: 12)).foregroundStyle(.secondary)
                .multilineTextAlignment(compact ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Chip("Source: \(r.source.rawValue)")
                Button {
                    state.reports[drive.id] = nil
                    state.loadHealth(drive)
                } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    .buttonStyle(SecondaryButtonStyle())
                    .controlSize(.small)
            }
            if r.status == .unknown && !fromTests {
                HStack(spacing: 8) {
                    Button("Run Fake Check") { state.tool = .fakeCheck }.buttonStyle(PrimaryButtonStyle())
                    Button("Surface Scan") { state.tool = .scan }.buttonStyle(SecondaryButtonStyle())
                }
            }
        }
    }

    // MARK: Test-based health

    private var testsCard: some View {
        let h = state.history[drive.key]
        return Card {
            SectionLabel("Health from tests")
            testRow("Fake Check", "checkmark.shield", h?.fake.map { f -> (String, HealthStatus, Date) in
                let st: HealthStatus = f.verdict == "genuine" ? .good : (f.verdict == "inconclusive" ? .unknown : .bad)
                let text = f.verdict == "genuine" ? "Genuine · \(ByteFormat.string(f.testedBytes)) verified"
                    : f.verdict == "fake" ? "FAKE · real ≈ \(ByteFormat.string(f.realBytes))"
                    : f.verdict == "damaged" ? "Errors found" : "Not enough free space"
                return (text, st, f.date)
            }, tool: .fakeCheck)
            testRow("Surface Scan", "square.grid.3x3.fill", h?.scan.map { s -> (String, HealthStatus, Date) in
                let st: HealthStatus = s.bad > 0 ? .bad : (s.verySlow > 0 ? .caution : (s.complete ? .good : .unknown))
                let text = s.bad > 0 ? "\(s.bad) unreadable sectors"
                    : (s.complete ? "No bad sectors\(s.verySlow > 0 ? " · \(s.verySlow) very slow areas" : "")" : "Stopped after \(ByteFormat.string(s.scannedBytes))")
                return (text, st, s.date)
            }, tool: .scan)
            testRow("Speed Test", "speedometer", h?.speed.map { s -> (String, HealthStatus, Date) in
                let text = [s.seqRead.map { "Read \(ByteFormat.speed($0))" }, s.seqWrite.map { "Write \(ByteFormat.speed($0))" }]
                    .compactMap { $0 }.joined(separator: " · ")
                return (text.isEmpty ? "Partial result" : text, .unknown, s.date)
            }, tool: .speed)
        }
    }

    private func testRow(_ name: String, _ symbol: String, _ result: (String, HealthStatus, Date)?, tool: Tool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(Palette.accent).frame(width: 18)
            Text(name).font(.system(size: 12.5, weight: .medium)).frame(width: 96, alignment: .leading)
            if let (text, st, date) = result {
                Circle().fill(st == .unknown ? Palette.accent : st.color).frame(width: 7, height: 7)
                Text(text).font(.system(size: 12)).lineLimit(1)
                Spacer(minLength: 6)
                Text(date, style: .date).font(.system(size: 10.5)).foregroundStyle(.secondary)
            } else {
                Text("Not run yet").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer(minLength: 6)
                Button("Run") { state.tool = tool }.buttonStyle(.link).font(.system(size: 12))
            }
        }
    }

    private func title(_ s: HealthStatus) -> String {
        switch s {
        case .good: return "This drive is healthy"
        case .caution: return "Caution — keep an eye on this drive"
        case .bad: return "Bad — back up your data now"
        case .unknown: return "No health data from this drive"
        }
    }

    private func testsHeadline(_ s: HealthStatus) -> String {
        switch s {
        case .good: return "Passed your tests"
        case .caution: return "Slow areas found"
        case .bad: return "Failed a test: don't trust this drive"
        case .unknown: return "No health data from this drive"
        }
    }

    private func subtitle(_ r: HealthReport) -> String {
        if fromTests { return "This drive doesn't report SMART data, so this status comes from the tests you've run on it (see below)." }
        if let note = r.note { return note }
        switch r.status {
        case .good: return "No warning signs. The percentage is the drive's remaining rated life."
        case .caution: return "Warning signs were found. See the assessment below for details."
        case .bad: return "The drive reports serious problems. Copy important files off it as soon as possible."
        case .unknown: return ""
        }
    }

    // MARK: Stats

    private func stats(_ r: HealthReport) -> some View {
        var tiles: [StatTile] = []
        if let t = r.temperatureC {
            let hot = (r.temperatureWarnC.map { t >= $0 } ?? false) || t >= 70
            tiles.append(StatTile(title: "Temperature", value: state.temperatureString(Double(t)), symbol: "thermometer.medium",
                                  tint: hot ? Palette.caution : Palette.accent, trend: state.temperatures[drive.id]))
        }
        if let h = r.powerOnHours {
            tiles.append(StatTile(title: "Power-on time", value: "\(h.formatted()) h", detail: days(h), symbol: "clock"))
        }
        if let c = r.powerCycles { tiles.append(StatTile(title: "Power cycles", value: c.formatted(), symbol: "power")) }
        if let w = r.bytesWritten { tiles.append(StatTile(title: "Data written", value: ByteFormat.string(Int64(min(w, 9e18))), symbol: "square.and.arrow.down")) }
        if let rd = r.bytesRead { tiles.append(StatTile(title: "Data read", value: ByteFormat.string(Int64(min(rd, 9e18))), symbol: "square.and.arrow.up")) }
        if let s = r.availableSparePercent { tiles.append(StatTile(title: "Spare blocks", value: "\(s)%", symbol: "square.stack.3d.up")) }
        if let u = r.unsafeShutdowns { tiles.append(StatTile(title: "Unsafe shutdowns", value: u.formatted(), symbol: "bolt.slash")) }
        if let m = r.mediaErrors {
            tiles.append(StatTile(title: r.source == .nvme ? "Media errors" : "Reallocated", value: m.formatted(),
                                  symbol: "exclamationmark.triangle", tint: m > 0 ? Palette.caution : Palette.accent))
        }
        return Group {
            if !tiles.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: compact ? 2 : 4), spacing: 10) {
                    ForEach(Array(tiles.enumerated()), id: \.offset) { $0.element }
                }
            }
        }
    }

    private func days(_ hours: Int64) -> String? {
        guard hours >= 48 else { return nil }
        let d = Double(hours) / 24
        return d >= 365 ? String(format: "%.1f years", d / 365) : String(format: "%.0f days", d)
    }

    // MARK: Assessment

    private func assessment(_ r: HealthReport) -> some View {
        Card {
            SectionLabel("Assessment")
            ForEach(r.factors, id: \.self) { f in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: f.severity.symbol).foregroundStyle(f.severity.color).font(.system(size: 13))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.title).font(.system(size: 12.5, weight: .semibold))
                        Text(f.detail).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    // MARK: Info

    private func info(_ r: HealthReport) -> some View {
        Card {
            HStack {
                SectionLabel("Drive")
                Spacer()
                Button { state.showSerials.toggle() } label: {
                    Image(systemName: state.showSerials ? "eye" : "eye.slash").font(.system(size: 11))
                }
                .buttonStyle(.plain).foregroundStyle(.secondary).help(state.showSerials ? "Hide serial number" : "Show serial number")
            }
            VStack(spacing: 0) {
                KeyValueRow(key: "Model", value: nonEmpty(r.model) ?? drive.displayName)
                KeyValueRow(key: "Serial number", value: serial(nonEmpty(r.serial) ?? nonEmpty(drive.serial)), mono: true)
                KeyValueRow(key: "Firmware", value: nonEmpty(r.firmware) ?? nonEmpty(drive.revision) ?? "—", mono: true)
                KeyValueRow(key: "Interface", value: drive.bus.label)
                if let link = drive.linkSpeedLabel { KeyValueRow(key: "USB link", value: link) }
                KeyValueRow(key: "Connection", value: connection)
                KeyValueRow(key: "Capacity", value: "\(ByteFormat.string(drive.sizeBytes, digits: 2))  (\(drive.sizeBytes.formatted()) bytes)")
                KeyValueRow(key: "Sector size", value: "\(drive.blockSize) bytes")
                KeyValueRow(key: "Media", value: drive.isSolidState.map { $0 ? "Solid state (flash)" : "Rotational (HDD)" } ?? "—")
                KeyValueRow(key: "Device", value: "/dev/\(drive.bsdName)", mono: true)
                ForEach(drive.volumes) { v in
                    KeyValueRow(key: "Volume", value: "\(v.name) — \(v.fileSystem), \(ByteFormat.string(v.freeBytes)) free of \(ByteFormat.string(v.totalBytes))")
                }
            }
        }
    }

    private var connection: String {
        var parts: [String] = [drive.isInternal ? "Internal" : "External"]
        if drive.isRemovableMedia { parts.append("removable media") }
        if drive.isEjectable { parts.append("ejectable") }
        return parts.joined(separator: ", ")
    }

    private func nonEmpty(_ s: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        return s
    }

    private func serial(_ s: String?) -> String {
        guard let s else { return "—" }
        if state.showSerials { return s }
        return String(s.prefix(2)) + String(repeating: "•", count: max(4, min(10, s.count - 2)))
    }

    // MARK: Raw details

    @ViewBuilder
    private func details(_ r: HealthReport) -> some View {
        if !r.rows.isEmpty || !r.attributes.isEmpty {
            Card {
                Button { withAnimation(.easeOut(duration: 0.15)) { showDetails.toggle() } } label: {
                    HStack {
                        SectionLabel(r.attributes.isEmpty ? "SMART details" : "SMART attributes")
                        Spacer()
                        Image(systemName: "chevron.down").rotationEffect(.degrees(showDetails ? 180 : 0))
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if showDetails {
                    VStack(spacing: 0) {
                        ForEach(r.rows, id: \.self) { KeyValueRow(key: $0.label, value: $0.value, mono: true) }
                    }
                    if !r.attributes.isEmpty { AttributeTable(attributes: r.attributes) }
                }
            }
        }
    }
}

private struct AttributeTable: View {
    let attributes: [ATAAttribute]
    var body: some View {
        VStack(spacing: 0) {
            row("ID", "Attribute", "Value", "Worst", "Thresh", "Raw", header: true)
            ForEach(attributes, id: \.self) { a in
                row(String(format: "%02X", a.id), a.name, "\(a.value)", "\(a.worst)", a.threshold > 0 ? "\(a.threshold)" : "—", a.rawString,
                    warn: a.threshold > 0 && a.value <= a.threshold)
            }
        }
        .font(.system(size: 11, design: .monospaced))
    }
    private func row(_ id: String, _ name: String, _ v: String, _ w: String, _ t: String, _ raw: String,
                     header: Bool = false, warn: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(id).frame(width: 26, alignment: .leading)
            Text(name).frame(maxWidth: .infinity, alignment: .leading).lineLimit(1)
            Text(v).frame(width: 40, alignment: .trailing)
            Text(w).frame(width: 40, alignment: .trailing)
            Text(t).frame(width: 44, alignment: .trailing)
            Text(raw).frame(width: 90, alignment: .trailing).lineLimit(1)
        }
        .foregroundStyle(header ? Color.secondary : (warn ? Palette.bad : Color.primary))
        .padding(.vertical, 3)
    }
}
