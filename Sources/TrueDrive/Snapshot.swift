// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import AppKit
import DriveCore
import SwiftUI

/// `TrueDrive --snapshot out.png [--compact] [--dark] [--tool health|fakeCheck|speed|scan]`
/// Renders the real UI offscreen to a PNG (used to generate README screenshots).
enum Snapshot {
    static func runIfRequested(_ args: [String]) -> Bool {
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return false }
        let out = args[i + 1]
        let compact = args.contains("--compact")
        let dark = args.contains("--dark")
        let tool = args.firstIndex(of: "--tool").flatMap { j in j + 1 < args.count ? Tool(rawValue: args[j + 1]) : nil }

        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)

        MainActor.assumeIsolated {
            let state = AppState.shared
            state.start()
            if let tool { state.tool = tool }
            let size = compact ? RootView.compactSize : RootView.fullSize
            let savedCompact = state.compact, savedAppearance = state.appearance
            state.compact = compact
            state.appearance = dark ? "dark" : "light"

            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                                  styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.appearance = app.appearance
            let host = NSHostingView(rootView: RootView().environmentObject(state))
            host.frame = NSRect(origin: .zero, size: size)
            window.contentView = host

            // Let drive discovery and the health read finish.
            RunLoop.main.run(until: Date().addingTimeInterval(2.5))
            if let j = args.firstIndex(of: "--drive"), j + 1 < args.count { state.selectedID = args[j + 1] }
            if args.contains("--settings") { state.modal = .settings }
            if args.contains("--about") { state.modal = .about }
            if args.contains("--secret") { state.modal = .secret }
            if args.contains("--erase"), let d = state.selected { state.modal = .erase(d) }
            if args.contains("--fix"), let d = state.selected {
                var r = CapacityResult(advertisedBytes: d.sizeBytes, usedBeforeBytes: 0)
                r.testedBytes = d.sizeBytes; r.okBytes = d.sizeBytes / 4; r.corruptBytes = d.sizeBytes * 3 / 4; r.firstBadOffset = d.sizeBytes / 4
                state.modal = .fix(d, r)
            }
            if args.contains("--toast"), let d = state.selected { state.show(Toast(kind: .newDevice(d)), for: 60) }
            if args.contains("--demo"), let d = state.selected { loadDemo(state: state, drive: d) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            host.layoutSubtreeIfNeeded()
            // Render at 2x for crisp README images.
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                       bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = size
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
            state.compact = savedCompact
            state.appearance = savedAppearance
        }
        return true
    }

    /// Fills the current tool with a representative state, using speeds measured on a real
    /// SanDisk Ultra over USB 2.0 (23 MB/s burst write, ~40 MB/s read).
    @MainActor static func loadDemo(state: AppState, drive d: DriveInfo) {
        func wave(_ n: Int, _ base: Double, _ spread: Double) -> [Double] {
            (0..<n).map { (i: Int) -> Double in
                let smooth: Double = sin(Double(i) / 4.3) * 0.5
                let jitter: Double = Double((i * 7919) % 13) / 26
                return base + spread * (smooth + jitter)
            }
        }
        switch state.tool {
        case .fakeCheck:
            let total = d.volumes.first?.freeBytes ?? d.sizeBytes
            let done = Int64(Double(total) * 0.62)
            state.capacity.loadDemo(drive: d, progress: .init(phase: .verifying, bytesDone: done, bytesTotal: total,
                                    bytesPerSecond: 40.3e6, okBytes: done, badBytes: 0),
                                    history: wave(90, 39.5e6, 2e6), started: Date().addingTimeInterval(-(88 * 60)))
        case .speed:
            state.bench.loadDemo(drive: d, results: [
                BenchResult(kind: .seqRead, bytesPerSecond: 40.8e6, iops: nil),
                BenchResult(kind: .seqWrite, bytesPerSecond: 23.2e6, iops: nil),
                BenchResult(kind: .rndRead, bytesPerSecond: 1286 * 4096, iops: 1286),
                BenchResult(kind: .rndWrite, bytesPerSecond: 429 * 4096, iops: 429)])
        case .scan:
            var snap = ScanSnapshot(device: d.bsdName, cellCount: ScanJob.cellCount)
            let scanned = Int(Double(ScanJob.cellCount) * 0.68)
            for i in 0..<scanned { snap.cells[i] = 1 }
            for i in [97, 211, 212, 344] where i < scanned { snap.cells[i] = 2 }
            if scanned > 290 { snap.cells[290] = 3 }
            snap.totalBytes = d.sizeBytes
            snap.doneBytes = Int64(Double(d.sizeBytes) * 0.68)
            snap.bytesPerSecond = 40.1e6
            snap.slowCount = 4
            snap.verySlowCount = 1
            state.scan.loadDemo(drive: d, snapshot: snap, history: wave(90, 39.8e6, 1.6e6), started: Date().addingTimeInterval(-(9 * 60)))
        case .health:
            break
        }
    }
}
