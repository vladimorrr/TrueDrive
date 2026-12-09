// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import AppKit
import DriveCore
import Foundation
import SwiftUI

/// Keeps the Mac awake (but lets the display sleep) while a long test runs.
final class WakeLock {
    private var activity: NSObjectProtocol?
    func hold(_ reason: String) {
        guard activity == nil else { return }
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: reason)
    }
    func release() {
        if let a = activity { ProcessInfo.processInfo.endActivity(a) }
        activity = nil
    }
}

/// Speed samples for the live graph, at most two per second.
struct SpeedHistory {
    private(set) var values: [Double] = []
    private var last = 0.0
    mutating func add(_ v: Double, force: Bool = false) {
        let now = monotonicSeconds()
        guard force || now - last >= 0.5, v.isFinite, v > 0 else { return }
        last = now
        values.append(v)
        if values.count > 240 { values.removeFirst(values.count - 240) }
    }
    mutating func reset() { values = []; last = 0 }
    /// Screenshot mode only.
    mutating func load(_ v: [Double]) { values = v }
    var peak: Double { values.max() ?? 0 }
    var average: Double { values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count) }
}

// MARK: - Fake capacity check

@MainActor
final class CapacityJob: ObservableObject {
    enum State { case idle, running, finished(CapacityResult), failed(String), cancelled }

    @Published private(set) var state: State = .idle
    @Published private(set) var progress: CapacityTester.Progress?
    @Published private(set) var history = SpeedHistory()
    @Published private(set) var startedAt: Date?
    @Published private(set) var writtenTotal: Int64 = 0
    private(set) var driveID: String?
    private(set) var volume: VolumeInfo?
    private var token: CancelToken?
    private let wake = WakeLock()

    var isRunning: Bool { if case .running = state { return true }; return false }

    func start(drive: DriveInfo, volume: VolumeInfo, keepFiles: Bool, verifyOnly: Bool = false) {
        guard !isRunning else { return }
        let token = CancelToken()
        self.token = token
        driveID = drive.id
        self.volume = volume
        state = .running
        progress = nil
        history.reset()
        writtenTotal = 0
        startedAt = Date()
        wake.hold("\(AppInfo.name) fake capacity check")

        let tester = CapacityTester(volumePath: volume.mountPath)
        DispatchQueue.global(qos: .userInitiated).async {
            let report: (CapacityTester.Progress) -> Void = { p in
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if self.progress?.phase != p.phase { self.history.reset() }
                    if p.phase == .writing { self.writtenTotal = p.bytesDone }
                    self.progress = p
                    self.history.add(p.bytesPerSecond)
                }
            }
            let outcome: State
            do {
                let result = verifyOnly
                    ? try tester.verify(token: token, progress: report)
                    : try tester.run(token: token, keepFiles: keepFiles, progress: report)
                if verifyOnly && !keepFiles { try? CapacityTester.removeTestFiles(volumePath: volume.mountPath) }
                outcome = .finished(result)
            } catch is CancellationError {
                try? CapacityTester.removeTestFiles(volumePath: volume.mountPath)
                outcome = .cancelled
            } catch {
                if !keepFiles { try? CapacityTester.removeTestFiles(volumePath: volume.mountPath) }
                outcome = .failed(error.localizedDescription)
            }
            DispatchQueue.main.async { [weak self] in
                self?.state = outcome
                self?.wake.release()
                let app = AppState.shared
                switch outcome {
                case .finished(let r):
                    app.recordFakeResult(r, for: drive)
                    app.updateHistory(drive) {
                        $0.fake = .init(date: Date(), verdict: r.verdict.rawValue, okBytes: r.okBytes, testedBytes: r.testedBytes, realBytes: r.estimatedRealBytes)
                    }
                    let (title, symbol, tint): (String, String, Color) = {
                        switch r.verdict {
                        case .genuine: return ("Fake Check: \(drive.displayName) is genuine", "checkmark.seal.fill", Palette.good)
                        case .fake: return ("Fake Check: \(drive.displayName) is FAKE", "xmark.seal.fill", Palette.bad)
                        case .damaged: return ("Fake Check found errors on \(drive.displayName)", "exclamationmark.triangle.fill", Palette.caution)
                        case .inconclusive: return ("Fake Check: not enough free space", "questionmark.circle.fill", Palette.unknown)
                        }
                    }()
                    app.announce(title, "Verified \(ByteFormat.string(r.okBytes)) of \(ByteFormat.string(r.testedBytes)).", symbol: symbol, tint: tint)
                case .failed(let m):
                    app.announce("Fake Check stopped", m, symbol: "xmark.octagon.fill", tint: Palette.bad)
                default: break
                }
                app.refresh()
            }
        }
    }

    func cancel() { token?.cancel() }

    func reset() { if !isRunning { state = .idle; progress = nil; history.reset() } }

    /// Screenshot mode only: shows a test in progress.
    func loadDemo(drive: DriveInfo, progress p: CapacityTester.Progress, history h: [Double], started: Date) {
        driveID = drive.id; state = .running; progress = p; history.load(h); startedAt = started
    }

    func cancelAndCleanUpNow() {
        token?.cancel()
        if let v = volume { try? CapacityTester.removeTestFiles(volumePath: v.mountPath) }
    }
}

// MARK: - Speed test

@MainActor
final class BenchJob: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var results: [BenchKind: BenchResult] = [:]
    @Published private(set) var current: BenchKind?
    @Published private(set) var fraction = 0.0
    @Published private(set) var liveSpeed = 0.0
    @Published private(set) var history = SpeedHistory()
    @Published private(set) var error: String?
    @Published private(set) var startedAt: Date?
    @Published private(set) var readOnly = false
    private(set) var driveID: String?
    private var peaks: [BenchKind: Double] = [:]
    private var token: CancelToken?
    private let wake = WakeLock()

    /// `readOnly` measures read speed from existing files without writing anything.
    func start(drive: DriveInfo, volume: VolumeInfo, size: Int64, readOnly: Bool = false) {
        guard !isRunning else { return }
        let token = CancelToken()
        self.token = token
        driveID = drive.id
        self.readOnly = readOnly
        isRunning = true
        results = [:]
        peaks = [:]
        error = nil
        current = nil
        startedAt = Date()
        history.reset()
        wake.hold("\(AppInfo.name) speed test")

        DispatchQueue.global(qos: .userInitiated).async {
            var failure: String?
            var cancelled = false
            let progress: (BenchKind, Double, Double) -> Void = { kind, f, bps in
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if self.current != kind { self.history.reset() }
                    self.current = kind; self.fraction = f; self.liveSpeed = bps
                    if f < 1 { self.peaks[kind] = max(self.peaks[kind] ?? 0, bps) }
                    self.history.add(bps)
                }
            }
            let result: (BenchResult) -> Void = { r in DispatchQueue.main.async { [weak self] in self?.results[r.kind] = r } }
            do {
                if readOnly {
                    try ReadOnlyBenchmark(volumePath: volume.mountPath, budget: size).run(token: token, onProgress: progress, onResult: result)
                } else {
                    try Benchmark(volumePath: volume.mountPath, fileSize: size).run(token: token, onProgress: progress, onResult: result)
                }
            } catch is CancellationError {
                cancelled = true
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                // Stopped early: keep the best speed reached in the unfinished test.
                if cancelled, let k = self.current, self.results[k] == nil, let peak = self.peaks[k], peak > 0 {
                    self.results[k] = BenchResult(kind: k, bytesPerSecond: peak, iops: k == .rndRead || k == .rndWrite ? peak / 4096 : nil, partial: true)
                }
                self.isRunning = false
                self.current = nil
                self.error = failure
                self.wake.release()
                let r = self.results
                if !r.isEmpty {
                    AppState.shared.updateHistory(drive) {
                        $0.speed = .init(date: Date(), seqRead: r[.seqRead]?.bytesPerSecond, seqWrite: r[.seqWrite]?.bytesPerSecond,
                                         rndRead: r[.rndRead]?.bytesPerSecond, rndWrite: r[.rndWrite]?.bytesPerSecond)
                    }
                }
                if failure == nil, !cancelled, let rd = r[.seqRead] {
                    let w = r[.seqWrite].map { ", write \(ByteFormat.speed($0.bytesPerSecond))" } ?? ""
                    AppState.shared.announce("Speed test finished", "\(drive.displayName): read \(ByteFormat.speed(rd.bytesPerSecond))\(w).",
                                             symbol: "speedometer", tint: Palette.accent)
                }
            }
        }
    }

    func cancel() { token?.cancel() }

    /// Screenshot mode only: shows finished results.
    func loadDemo(drive: DriveInfo, results r: [BenchResult]) {
        driveID = drive.id
        for x in r { results[x.kind] = x }
    }
}

// MARK: - Surface scan

@MainActor
final class ScanJob: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var snapshot: ScanSnapshot?
    @Published private(set) var history = SpeedHistory()
    @Published private(set) var error: String?
    @Published private(set) var startedAt: Date?
    private(set) var driveID: String?
    private var token: CancelToken?
    private let wake = WakeLock()
    static let cellCount = 600

    func start(drive: DriveInfo) {
        guard !isRunning, SurfaceScanner.isValidWholeDisk(drive.bsdName) else { return }
        let token = CancelToken()
        self.token = token
        driveID = drive.id
        isRunning = true
        error = nil
        snapshot = nil
        startedAt = Date()
        history.reset()
        wake.hold("\(AppInfo.name) surface scan")

        let scanner = SurfaceScanner(bsdName: drive.bsdName, cellCount: Self.cellCount)
        DispatchQueue.global(qos: .userInitiated).async {
            let final = scanner.run(token: token) { snap in
                DispatchQueue.main.async { [weak self] in self?.apply(snap) }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.apply(final)
                self.finish(drive: drive, error: final.error)
            }
        }
    }

    private func apply(_ snap: ScanSnapshot) {
        snapshot = snap
        if snap.bytesPerSecond > 0 { history.add(snap.bytesPerSecond) }
    }

    private func finish(drive: DriveInfo, error: String?) {
        token = nil
        isRunning = false
        self.error = error
        wake.release()
        guard let s = snapshot, error == nil, s.doneBytes > 0 else { return }
        AppState.shared.updateHistory(drive) {
            $0.scan = .init(date: Date(), bad: s.badSectorCount, slow: s.slowCount, verySlow: s.verySlowCount,
                            scannedBytes: s.doneBytes, complete: s.finished && !s.cancelled)
        }
        if s.finished && !s.cancelled {
            let clean = s.badSectorCount == 0
            AppState.shared.announce(clean ? "Surface scan: no bad sectors" : "Surface scan: \(s.badSectorCount) unreadable sectors",
                                     "Scanned \(ByteFormat.string(s.doneBytes)).",
                                     symbol: clean ? "checkmark.seal.fill" : "xmark.octagon.fill", tint: clean ? Palette.good : Palette.bad)
        }
    }

    /// Screenshot mode only: shows a scan in progress.
    func loadDemo(drive: DriveInfo, snapshot snap: ScanSnapshot, history h: [Double], started: Date) {
        driveID = drive.id; isRunning = true; snapshot = snap; history.load(h); startedAt = started
    }

    func cancel() { token?.cancel() }
}
