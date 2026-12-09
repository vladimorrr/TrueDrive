// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import AppKit
import Combine
import DriveCore
import SwiftUI

enum Tool: String, CaseIterable, Identifiable {
    case health, fakeCheck, speed, scan
    var id: String { rawValue }
    var title: String {
        switch self {
        case .health: return "Health"
        case .fakeCheck: return "Fake Check"
        case .speed: return "Speed"
        case .scan: return "Surface Scan"
        }
    }
    var shortTitle: String { self == .scan ? "Scan" : title }
    var symbol: String {
        switch self {
        case .health: return "heart.text.square"
        case .fakeCheck: return "checkmark.shield"
        case .speed: return "speedometer"
        case .scan: return "square.grid.3x3.fill"
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var drives: [DriveInfo] = []
    @Published var selectedID: String?
    @Published var tool: Tool = .health
    @Published var reports: [String: HealthReport] = [:]
    @Published var loadingHealth: Set<String> = []
    /// Recent temperature readings per drive (°C), newest last.
    @Published var temperatures: [String: [Double]] = [:]
    @Published var lastRefresh = Date()

    @AppStorage("compactMode") var compact = false { willSet { objectWillChange.send() } }
    @AppStorage("appearance") var appearance = "light" { willSet { objectWillChange.send() } }
    @AppStorage("showDiskImages") var showDiskImages = false { willSet { objectWillChange.send() } }
    @AppStorage("protectInternal") var protectInternal = true { willSet { objectWillChange.send() } }
    @AppStorage("protectSystems") var protectSystems = true { willSet { objectWillChange.send() } }
    @AppStorage("showSerials") var showSerials = false { willSet { objectWillChange.send() } }
    @AppStorage("keepOnTop") var keepOnTop = false { willSet { objectWillChange.send() } }
    @AppStorage("showDevicePopup") var showDevicePopup = true { willSet { objectWillChange.send() } }
    @AppStorage("notifyOnFinish") var notifyOnFinish = true { willSet { objectWillChange.send() } }
    @AppStorage("tempUnit") var tempUnit = "C" { willSet { objectWillChange.send() } }

    @Published var modal: Modal?
    @Published var toast: Toast?
    /// Latest fake-capacity result per drive (by stable key), used by "Fix fake drive".
    @Published var fakeResults: [String: CapacityResult] = [:]
    /// Latest test results per drive (by stable key), persisted between launches.
    @Published var history: [String: DriveTestHistory] = [:]
    /// Live read/write throughput from macOS's own I/O counters.
    @Published var activity: [String: IOActivity] = [:]
    private var ioTimer: Timer?
    /// Per-volume contents summary (user files, leftover test files), read in the background.
    @Published var volumeSummaries: [String: VolumeInspector.Summary] = [:]
    /// Volumes whose test files are being deleted right now.
    @Published var deletingLeftovers: Set<String> = []
    weak var window: NSWindow?
    private var hasLoadedOnce = false
    private var toastTask: DispatchWorkItem?

    let capacity = CapacityJob()
    let bench = BenchJob()
    let scan = ScanJob()

    private var watcher: DiskWatcher?
    private var tempTimer: Timer?
    private var bag: Set<AnyCancellable> = []
    private let ioQueue = DispatchQueue(label: "truedrive.health", qos: .userInitiated)

    private init() {
        if let data = UserDefaults.standard.data(forKey: "fakeResults"),
           let saved = try? JSONDecoder().decode([String: CapacityResult].self, from: data) { fakeResults = saved }
        if let data = UserDefaults.standard.data(forKey: "testHistory"),
           let saved = try? JSONDecoder().decode([String: DriveTestHistory].self, from: data) { history = saved }
        // Re-render when any job publishes, so busy indicators everywhere stay current.
        for p in [capacity.objectWillChange, bench.objectWillChange, scan.objectWillChange] {
            p.receive(on: RunLoop.main).sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        }
    }

    var selected: DriveInfo? { drives.first { $0.id == selectedID } ?? drives.first }

    var isBusy: Bool { capacity.isRunning || bench.isRunning || scan.isRunning }

    /// The drive a running test is using, if any.
    var busyDriveID: String? {
        if capacity.isRunning { return capacity.driveID }
        if bench.isRunning { return bench.driveID }
        if scan.isRunning { return scan.driveID }
        return nil
    }

    func start() {
        refresh()
        watcher = DiskWatcher { [weak self] in self?.refresh() }
        watcher?.start()
        tempTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollTemperatures() }
        }
        ioTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollActivity() }
        }
    }

    func refresh() {
        let includeImages = showDiskImages
        ioQueue.async {
            let list = DiskEnumerator.listDrives(includeDiskImages: includeImages)
            DispatchQueue.main.async {
                let oldKeys = Set(self.drives.map(\.key)), newKeys = Set(list.map(\.key))
                let added = list.filter { !oldKeys.contains($0.key) && !$0.containsBootVolume }
                let removed = self.drives.filter { !newKeys.contains($0.key) }
                self.drives = list
                self.lastRefresh = Date()
                if self.hasLoadedOnce {
                    if let d = added.first {
                        if !self.isBusy && self.modal == nil { self.selectedID = d.id }
                        if self.showDevicePopup { self.show(Toast(kind: .newDevice(d)), for: 12) }
                    } else if let d = removed.first {
                        self.show(Toast(kind: .info("\(d.displayName) was disconnected", "eject", .secondary)), for: 4)
                    }
                }
                self.hasLoadedOnce = true
                if self.selectedID == nil || !list.contains(where: { $0.id == self.selectedID }) {
                    // Prefer the first external drive: that's usually what people came to test.
                    self.selectedID = (list.first { !$0.isInternal } ?? list.first)?.id
                }
                for d in list where self.reports[d.id] == nil { self.loadHealth(d) }
                self.refreshVolumeSummaries(list)
                let ids = Set(list.map(\.id))
                self.reports = self.reports.filter { ids.contains($0.key) }
            }
        }
    }

    func loadHealth(_ drive: DriveInfo) {
        guard !loadingHealth.contains(drive.id) else { return }
        loadingHealth.insert(drive.id)
        ioQueue.async {
            let r = HealthEngine.report(for: drive)
            DispatchQueue.main.async {
                self.reports[drive.id] = r
                self.loadingHealth.remove(drive.id)
                if let t = r.temperatureC { self.appendTemperature(Double(t), for: drive.id) }
            }
        }
    }

    private func pollTemperatures() {
        var targets = Set<String>()
        if let s = selected?.id { targets.insert(s) }
        if let b = busyDriveID { targets.insert(b) }
        let drives = self.drives.filter { targets.contains($0.id) && $0.hasNativeSMART }
        guard !drives.isEmpty else { return }
        ioQueue.async {
            let readings = drives.compactMap { d in HealthEngine.temperature(for: d).map { (d.id, $0) } }
            DispatchQueue.main.async {
                for (id, t) in readings {
                    self.appendTemperature(Double(t), for: id)
                    self.reports[id]?.temperatureC = t
                }
            }
        }
    }

    private func pollActivity() {
        var ids = Set<String>()
        if let s = selected?.bsdName { ids.insert(s) }
        if let b = busyDriveID { ids.insert(b) }
        guard !ids.isEmpty else { return }
        ioQueue.async {
            let now = monotonicSeconds()
            let readings = ids.compactMap { id in IOStatistics.counters(bsd: id).map { (id, $0) } }
            DispatchQueue.main.async {
                for (id, c) in readings {
                    var a = self.activity[id] ?? IOActivity()
                    a.add(c, at: now)
                    self.activity[id] = a
                }
            }
        }
    }

    /// Reads volume contents in the background (directory listings can stall on slow or busy drives).
    func refreshVolumeSummaries(_ drives: [DriveInfo]? = nil) {
        let vols = (drives ?? self.drives).flatMap { $0.volumes }.filter { !$0.isBoot }
        DispatchQueue.global(qos: .utility).async {
            var out: [String: VolumeInspector.Summary] = [:]
            for v in vols { out[v.mountPath] = VolumeInspector.summary(at: v.mountPath) }
            DispatchQueue.main.async { self.volumeSummaries = out }
        }
    }

    func deleteLeftovers(_ v: VolumeInfo) {
        guard !deletingLeftovers.contains(v.mountPath) else { return }
        deletingLeftovers.insert(v.mountPath)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try CapacityTester.removeTestFiles(volumePath: v.mountPath) }
            DispatchQueue.main.async {
                self.deletingLeftovers.remove(v.mountPath)
                if case .failure(let e) = result {
                    self.show(Toast(kind: .info("Couldn't delete test files: \(e.localizedDescription)", "xmark.octagon.fill", Palette.bad)), for: 6)
                } else {
                    self.show(Toast(kind: .info("Test files deleted from \u{201C}\(v.name)\u{201D}", "trash", Palette.accent)), for: 3)
                }
                self.refresh()
            }
        }
    }

    func updateHistory(_ drive: DriveInfo, _ change: (inout DriveTestHistory) -> Void) {
        var h = history[drive.key] ?? DriveTestHistory()
        change(&h)
        history[drive.key] = h
        if let data = try? JSONEncoder().encode(history) { UserDefaults.standard.set(data, forKey: "testHistory") }
    }

    private func appendTemperature(_ t: Double, for id: String) {
        var h = temperatures[id] ?? []
        h.append(t)
        if h.count > 120 { h.removeFirst(h.count - 120) }
        temperatures[id] = h
    }

    var policy: SafetyPolicy { SafetyPolicy(protectInternal: protectInternal, protectSystems: protectSystems) }

    /// Why write tests / erasing are blocked for this drive (nil = allowed).
    func writeBlock(_ drive: DriveInfo) -> String? { drive.writeBlock(policy: policy) }
    func canWrite(_ drive: DriveInfo) -> Bool { writeBlock(drive) == nil }

    func select(_ drive: DriveInfo, tool: Tool? = nil) {
        selectedID = drive.id
        if let tool { self.tool = tool }
    }

    // MARK: Toasts & notifications

    func show(_ toast: Toast, for seconds: Double = 5) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { self.toast = toast }
        scheduleToastDismiss(after: seconds)
    }

    func scheduleToastDismiss(after seconds: Double) {
        toastTask?.cancel()
        let id = toast?.id
        let task = DispatchWorkItem { [weak self] in
            guard let self, self.toast?.id == id else { return }
            withAnimation(.easeOut(duration: 0.2)) { self.toast = nil }
        }
        toastTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: task)
    }

    func pauseToastDismiss() { toastTask?.cancel() }

    func dismissToast() {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { toast = nil }
    }

    /// In-app toast, plus a system notification when the app is in the background.
    func announce(_ title: String, _ body: String, symbol: String, tint: Color) {
        show(Toast(kind: .info(title, symbol, tint)), for: 6)
        if notifyOnFinish && !NSApp.isActive { Notifier.post(title: title, body: body) }
    }

    func temperatureString(_ celsius: Double) -> String {
        tempUnit == "F" ? "\(Int((celsius * 9 / 5 + 32).rounded())) °F" : "\(Int(celsius.rounded())) °C"
    }

    func applyWindowLevel() { window?.level = keepOnTop ? .floating : .normal }

    func eject(_ drive: DriveInfo) {
        show(Toast(kind: .info("Ejecting \(drive.displayName)…", "eject", Palette.accent)), for: 10)
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try DiskFormatter.eject(drive)
                DispatchQueue.main.async { self.show(Toast(kind: .info("\(drive.displayName) can be safely removed", "checkmark.circle.fill", Palette.good)), for: 4) }
            } catch {
                DispatchQueue.main.async { self.show(Toast(kind: .info("Couldn't eject: \(error.localizedDescription)", "exclamationmark.triangle.fill", Palette.caution)), for: 6) }
            }
        }
    }

    /// Saves a full Markdown report (health, SMART, test results) chosen with a save panel.
    func saveReport(_ drive: DriveInfo) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(drive.displayName) – \(AppInfo.name) Report.md".replacingOccurrences(of: "/", with: "-")
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = reportMarkdown(drive)
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil
            DispatchQueue.main.async {
                self.show(Toast(kind: .info(ok ? "Report saved" : "Couldn't save the report", ok ? "doc.text.fill" : "xmark.octagon.fill", ok ? Palette.good : Palette.bad)), for: 3)
            }
        }
    }

    func reportMarkdown(_ drive: DriveInfo) -> String {
        let df = DateFormatter(); df.dateStyle = .medium; df.timeStyle = .short
        var o = ["# \(drive.displayName): drive report", "", "_\(AppInfo.name) \(AppInfo.version) · \(df.string(from: Date()))_", ""]
        o += ["## Drive", "", "| | |", "|---|---|",
              "| Model | \(drive.displayName) |",
              "| Capacity | \(ByteFormat.string(drive.sizeBytes, digits: 2)) (\(drive.sizeBytes) bytes) |",
              "| Interface | \(drive.bus.label)\(drive.linkSpeedLabel.map { ", \($0)" } ?? "") |",
              "| Connection | \(drive.isInternal ? "Internal" : "External")\(drive.isRemovableMedia ? ", removable" : "") |",
              "| Firmware | \(reports[drive.id]?.firmware ?? drive.revision) |",
              "| Write-protected | \(drive.isMediaWritable ? "No" : "Yes") |"]
        for v in drive.volumes { o.append("| Volume | \(v.name) (\(v.fileSystem)), \(ByteFormat.string(v.freeBytes)) free of \(ByteFormat.string(v.totalBytes)) |") }
        if let r = reports[drive.id] {
            o += ["", "## Health", "", "**\(r.status.rawValue)\(r.score.map { " · \($0)%" } ?? "")** (source: \(r.source.rawValue))", ""]
            if let t = r.temperatureC { o.append("- Temperature: \(temperatureString(Double(t)))") }
            if let h = r.powerOnHours { o.append("- Power-on hours: \(h)") }
            if let c = r.powerCycles { o.append("- Power cycles: \(c)") }
            if let w = r.bytesWritten { o.append("- Data written: \(ByteFormat.string(Int64(min(w, 9e18)), digits: 2))") }
            if let rd = r.bytesRead { o.append("- Data read: \(ByteFormat.string(Int64(min(rd, 9e18)), digits: 2))") }
            for f in r.factors { o.append("- \(f.title): \(f.detail)") }
            if let n = r.note { o += ["", n] }
            if !r.rows.isEmpty {
                o += ["", "### SMART details", "", "| Field | Value |", "|---|---|"]
                o += r.rows.map { "| \($0.label) | \($0.value) |" }
            }
            if !r.attributes.isEmpty {
                o += ["", "### SMART attributes", "", "| ID | Attribute | Value | Worst | Thresh | Raw |", "|---|---|---|---|---|---|"]
                o += r.attributes.map { "| \($0.id) | \($0.name) | \($0.value) | \($0.worst) | \($0.threshold) | \($0.rawString) |" }
            }
        }
        if let h = history[drive.key] {
            o += ["", "## Test results", ""]
            if let f = h.fake { o.append("- Fake Check (\(df.string(from: f.date))): **\(f.verdict.uppercased())**, \(ByteFormat.string(f.okBytes)) of \(ByteFormat.string(f.testedBytes)) verified, real capacity ≈ \(ByteFormat.string(f.realBytes))") }
            if let s = h.scan { o.append("- Surface Scan (\(df.string(from: s.date))): \(s.bad) unreadable sectors, \(s.slow) slow and \(s.verySlow) very slow areas, \(ByteFormat.string(s.scannedBytes)) scanned\(s.complete ? "" : " (stopped early)")") }
            if let s = h.speed {
                let parts = [s.seqRead.map { "SEQ read \(ByteFormat.speed($0))" }, s.seqWrite.map { "SEQ write \(ByteFormat.speed($0))" },
                             s.rndRead.map { "4K read \(ByteFormat.speed($0))" }, s.rndWrite.map { "4K write \(ByteFormat.speed($0))" }].compactMap { $0 }
                o.append("- Speed Test (\(df.string(from: s.date))): \(parts.joined(separator: ", "))")
            }
        }
        o += ["", "---", "Generated by \(AppInfo.name) · \(AppInfo.repoURL.absoluteString)"]
        return o.joined(separator: "\n") + "\n"
    }

    func copySummary(_ drive: DriveInfo) {
        var lines = ["\(drive.displayName) — \(ByteFormat.string(drive.sizeBytes)) \(drive.bus.label)"]
        if let r = reports[drive.id] {
            lines.append("Health: \(r.status.rawValue)\(r.score.map { " \($0)%" } ?? "") (\(r.source.rawValue))")
            if let t = r.temperatureC { lines.append("Temperature: \(temperatureString(Double(t)))") }
            if let h = r.powerOnHours { lines.append("Power-on hours: \(h)") }
            if let w = r.bytesWritten { lines.append("Data written: \(ByteFormat.string(Int64(min(w, 9e18))))") }
            if let f = r.firmware, !f.isEmpty { lines.append("Firmware: \(f)") }
        }
        if let f = fakeResults[drive.key] { lines.append("Fake Check: \(f.verdict.rawValue.uppercased()), real ≈ \(ByteFormat.string(f.estimatedRealBytes))") }
        for v in drive.volumes { lines.append("Volume: \(v.name) (\(v.fileSystem)) \(ByteFormat.string(v.freeBytes)) free of \(ByteFormat.string(v.totalBytes))") }
        lines.append("Checked with \(AppInfo.name) \(AppInfo.version)")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        show(Toast(kind: .info("Drive info copied", "doc.on.doc.fill", Palette.accent)), for: 2.5)
    }

    func applyAppearance() {
        switch appearance {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "system": NSApp.appearance = nil
        default: NSApp.appearance = NSAppearance(named: .aqua)
        }
    }

    func recordFakeResult(_ r: CapacityResult, for drive: DriveInfo) {
        if r.verdict == .fake { fakeResults[drive.key] = r } else { fakeResults[drive.key] = nil }
        if let data = try? JSONEncoder().encode(fakeResults) { UserDefaults.standard.set(data, forKey: "fakeResults") }
    }

    func stopAllForQuit() {
        capacity.cancelAndCleanUpNow()
        bench.cancel()
        scan.cancel()
    }
}

enum Modal: Identifiable {
    case erase(DriveInfo)
    case fix(DriveInfo, CapacityResult)
    case settings, about, secret
    var id: String {
        switch self {
        case .erase(let d): return "erase-\(d.id)"
        case .fix(let d, _): return "fix-\(d.id)"
        case .settings: return "settings"
        case .about: return "about"
        case .secret: return "secret"
        }
    }
}

/// Rolling read/write throughput for one drive.
struct IOActivity {
    private(set) var read: [Double] = []
    private(set) var write: [Double] = []
    private var last: IOCounters?
    private var lastTime = 0.0

    mutating func add(_ c: IOCounters, at t: Double) {
        if let last, t > lastTime {
            let dt = t - lastTime
            read.append(Double(c.bytesRead &- last.bytesRead) / dt)
            write.append(Double(c.bytesWritten &- last.bytesWritten) / dt)
            if read.count > 60 { read.removeFirst(); write.removeFirst() }
        }
        last = c
        lastTime = t
    }
    var readNow: Double { read.last ?? 0 }
    var writeNow: Double { write.last ?? 0 }
}

/// Most recent result of each test, per drive.
struct DriveTestHistory: Codable {
    struct Fake: Codable { var date: Date; var verdict: String; var okBytes: Int64; var testedBytes: Int64; var realBytes: Int64 }
    struct Scan: Codable { var date: Date; var bad: Int; var slow: Int; var verySlow: Int; var scannedBytes: Int64; var complete: Bool }
    struct Speed: Codable { var date: Date; var seqRead: Double?; var seqWrite: Double?; var rndRead: Double?; var rndWrite: Double? }
    var fake: Fake?
    var scan: Scan?
    var speed: Speed?

    /// Health judged from test results (for drives without SMART).
    var status: HealthStatus {
        if let f = fake, f.verdict == "fake" || f.verdict == "damaged" { return .bad }
        if let s = scan, s.bad > 0 { return .bad }
        if let s = scan, s.complete, s.verySlow > 0 { return .caution }
        if fake?.verdict == "genuine" || (scan?.complete == true) { return .good }
        return .unknown
    }
}

struct Toast: Identifiable {
    enum Kind {
        case newDevice(DriveInfo)
        case info(String, String, Color)
    }
    let id = UUID()
    let kind: Kind
}

import UserNotifications

enum Notifier {
    /// Only available inside a real .app bundle.
    static var available: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app") }

    static func requestPermission() {
        guard available else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(title: String, body: String) {
        guard available else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}
