// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import CDriveKit
import Foundation

public enum HealthStatus: String, Codable, Sendable {
    case good = "GOOD", caution = "CAUTION", bad = "BAD", unknown = "UNKNOWN"
}

public enum HealthSource: String, Codable, Sendable {
    case nvme = "NVMe SMART"
    case ata = "ATA SMART"
    case smartctl = "smartmontools"
    case diskutil = "macOS SMART status"
    case none = "Not available"
}

/// One reason the score moved, shown to the user so the number is explainable.
public struct HealthFactor: Codable, Hashable, Sendable {
    public enum Severity: String, Codable, Sendable { case info, caution, bad }
    public let title: String
    public let detail: String
    public let severity: Severity
}

public struct HealthReport: Codable, Sendable {
    public var source: HealthSource = .none
    public var status: HealthStatus = .unknown
    /// 0–100, nil when the drive reports nothing usable.
    public var score: Int?
    public var temperatureC: Int?
    public var temperatureWarnC: Int?
    public var powerOnHours: Int64?
    public var powerCycles: Int64?
    public var unsafeShutdowns: Int64?
    public var bytesWritten: Double?
    public var bytesRead: Double?
    public var mediaErrors: Int64?
    public var availableSparePercent: Int?
    public var percentUsed: Int?
    public var model: String?
    public var serial: String?
    public var firmware: String?
    public var factors: [HealthFactor] = []
    /// ATA attribute table (SATA drives).
    public var attributes: [ATAAttribute] = []
    /// Every raw value, for the "Details" table.
    public var rows: [Row] = []
    public var note: String?
    /// Overrides the generic status headline when there's a more specific one.
    public var headline: String?

    public struct Row: Codable, Hashable, Sendable {
        public let label: String
        public let value: String
    }

    public init() {}
}

// MARK: - NVMe log parsing

/// NVMe "SMART / Health Information" log page (NVMe base spec, log identifier 02h).
public struct NVMeHealthLog: Sendable {
    public var criticalWarning: UInt8 = 0
    public var temperatureK: Int = 0
    public var availableSpare: Int = 0
    public var spareThreshold: Int = 0
    public var percentUsed: Int = 0
    public var dataUnitsRead: Double = 0
    public var dataUnitsWritten: Double = 0
    public var hostReadCommands: Double = 0
    public var hostWriteCommands: Double = 0
    public var controllerBusyMinutes: Double = 0
    public var powerCycles: Double = 0
    public var powerOnHours: Double = 0
    public var unsafeShutdowns: Double = 0
    public var mediaErrors: Double = 0
    public var errorLogEntries: Double = 0
    public var warningTempMinutes: Int = 0
    public var criticalTempMinutes: Int = 0
    public var sensorTemperaturesK: [Int] = []

    public init() {}

    public init(bytes b: [UInt8]) {
        precondition(b.count >= 512)
        func u16(_ o: Int) -> Int { Int(b[o]) | Int(b[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        func u128(_ o: Int) -> Double {
            var lo: UInt64 = 0, hi: UInt64 = 0
            for i in 0..<8 { lo |= UInt64(b[o + i]) << (8 * UInt64(i)) }
            for i in 0..<8 { hi |= UInt64(b[o + 8 + i]) << (8 * UInt64(i)) }
            return Double(hi) * 18_446_744_073_709_551_616.0 + Double(lo)
        }
        criticalWarning = b[0]
        temperatureK = u16(1)
        availableSpare = Int(b[3])
        spareThreshold = Int(b[4])
        percentUsed = Int(b[5])
        dataUnitsRead = u128(32)
        dataUnitsWritten = u128(48)
        hostReadCommands = u128(64)
        hostWriteCommands = u128(80)
        controllerBusyMinutes = u128(96)
        powerCycles = u128(112)
        powerOnHours = u128(128)
        unsafeShutdowns = u128(144)
        mediaErrors = u128(160)
        errorLogEntries = u128(176)
        warningTempMinutes = u32(192)
        criticalTempMinutes = u32(196)
        sensorTemperaturesK = (0..<8).map { u16(200 + 2 * $0) }.filter { $0 > 0 }
    }

    /// NVMe data units are 1000 × 512 bytes.
    public var bytesRead: Double { dataUnitsRead * 512_000 }
    public var bytesWritten: Double { dataUnitsWritten * 512_000 }
    public var temperatureC: Int? { temperatureK > 0 ? temperatureK - 273 : nil }
}

/// Fields from NVMe Identify Controller that we display.
public struct NVMeIdentify: Sendable {
    public var model = "", serial = "", firmware = ""
    public var warningTempK = 0, criticalTempK = 0

    public init(bytes b: [UInt8]) {
        func ascii(_ o: Int, _ n: Int) -> String {
            String(decoding: b[o..<o + n].filter { $0 >= 0x20 && $0 < 0x7F }, as: UTF8.self)
                .trimmingCharacters(in: .whitespaces)
        }
        serial = ascii(4, 20)
        model = ascii(24, 40)
        firmware = ascii(64, 8)
        warningTempK = Int(b[266]) | Int(b[267]) << 8
        criticalTempK = Int(b[268]) | Int(b[269]) << 8
    }
}

// MARK: - Scoring

public enum HealthScoring {

    /// Score = remaining rated endurance (100 − "Percentage Used"), with
    /// deductions or caps for anything that signals real trouble.
    public static func evaluate(nvme log: NVMeHealthLog, warnTempC: Int? = nil) -> (Int, HealthStatus, [HealthFactor]) {
        var score = max(0, 100 - min(log.percentUsed, 100))
        var factors: [HealthFactor] = []
        var cap = 100
        var caution = false

        factors.append(HealthFactor(
            title: "Wear: \(log.percentUsed)% of rated life used",
            detail: "The drive's own estimate of how much of its write endurance is used up.",
            severity: log.percentUsed >= 90 ? .bad : (log.percentUsed >= 70 ? .caution : .info)))

        let cw = log.criticalWarning
        if cw & 0x01 != 0 || (log.spareThreshold > 0 && log.availableSpare < log.spareThreshold) {
            cap = min(cap, 10)
            factors.append(HealthFactor(title: "Spare blocks below threshold",
                detail: "Available spare is \(log.availableSpare)% (threshold \(log.spareThreshold)%). The drive is running out of replacement blocks.",
                severity: .bad))
        }
        if cw & 0x04 != 0 {
            cap = min(cap, 5)
            factors.append(HealthFactor(title: "Reliability degraded",
                detail: "The drive reports degraded reliability due to media or internal errors. Back up now.", severity: .bad))
        }
        if cw & 0x08 != 0 {
            cap = min(cap, 5)
            factors.append(HealthFactor(title: "Drive is in read-only mode",
                detail: "The drive has locked itself read-only to protect your data. Back up now.", severity: .bad))
        }
        if cw & 0x10 != 0 {
            cap = min(cap, 10)
            factors.append(HealthFactor(title: "Volatile memory backup failed",
                detail: "The drive's power-loss protection has failed.", severity: .bad))
        }
        if cw & 0x02 != 0 {
            caution = true
            score -= 5
            factors.append(HealthFactor(title: "Temperature warning",
                detail: "The drive is reporting a temperature outside its safe range.", severity: .caution))
        }
        if log.mediaErrors > 0 {
            caution = true
            let penalty = log.mediaErrors > 100 ? 25 : (log.mediaErrors > 10 ? 15 : 10)
            score -= penalty
            factors.append(HealthFactor(title: "\(Int64(log.mediaErrors)) media / data-integrity errors",
                detail: "Unrecovered data errors were found. Even a few are worth watching (−\(penalty)).",
                severity: .caution))
        }
        if let t = log.temperatureC, let w = warnTempC, w > 0, t >= w {
            caution = true
            factors.append(HealthFactor(title: "Running hot (\(t)°C)",
                detail: "At or above the drive's warning temperature of \(w)°C.", severity: .caution))
        }
        if log.criticalTempMinutes > 0 {
            factors.append(HealthFactor(title: "Time above critical temperature: \(log.criticalTempMinutes) min",
                detail: "Lifetime minutes spent above the critical temperature.", severity: .info))
        }

        score = max(0, min(score, cap))
        return (score, status(score: score, capped: cap < 100, caution: caution), factors)
    }

    static func status(score: Int, capped: Bool, caution: Bool) -> HealthStatus {
        if capped || score <= 10 { return .bad }
        if caution || score < 30 { return .caution }
        return .good
    }

    /// ATA/SATA attributes (from smartmontools).
    public static func evaluate(ata attrs: [ATAAttribute], passed: Bool?) -> (Int, HealthStatus, [HealthFactor]) {
        var factors: [HealthFactor] = []
        var cap = 100
        var caution = false
        func attr(_ id: Int) -> ATAAttribute? { attrs.first { $0.id == id } }

        // Remaining-life attributes, in order of preference (vendor specific).
        var score = 100
        for id in [231, 202, 169, 233, 177] {
            if let a = attr(id), a.value > 0, a.value <= 100 {
                score = a.value
                factors.append(HealthFactor(title: "Life remaining: \(a.value)%",
                    detail: "From attribute \(a.id) (\(a.name)).",
                    severity: a.value <= 10 ? .bad : (a.value < 30 ? .caution : .info)))
                break
            }
        }

        let checks: [(Int, String, String, Int)] = [
            (5, "reallocated sectors", "Bad sectors that were replaced with spares.", 30),
            (197, "pending sectors", "Sectors waiting to be remapped because they could not be read.", 30),
            (198, "offline uncorrectable sectors", "Sectors that could not be read during self-tests.", 30),
            (187, "reported uncorrectable errors", "Errors the drive could not correct.", 20),
        ]
        for (id, name, detail, maxPenalty) in checks {
            if let a = attr(id), a.raw > 0 {
                caution = true
                let penalty = min(maxPenalty, 5 + Int(min(a.raw, 1_000_000)) / 2)
                score -= penalty
                factors.append(HealthFactor(title: "\(a.raw) \(name)", detail: "\(detail) (−\(penalty))", severity: .caution))
            }
        }
        for a in attrs where a.threshold > 0 && a.value <= a.threshold {
            cap = min(cap, 5)
            factors.append(HealthFactor(title: "Attribute \(a.id) \(a.name) failed",
                detail: "Value \(a.value) is at or below the failure threshold \(a.threshold).", severity: .bad))
        }
        if passed == false {
            cap = min(cap, 5)
            factors.append(HealthFactor(title: "SMART overall test: FAILED",
                detail: "The drive predicts its own failure. Back up now.", severity: .bad))
        }
        score = max(0, min(score, cap))
        return (score, status(score: score, capped: cap < 100, caution: caution), factors)
    }
}

public struct ATAAttribute: Codable, Hashable, Sendable {
    public let id: Int
    public let name: String
    public let value: Int
    public let worst: Int
    public let threshold: Int
    public let raw: Int64
    public let rawString: String
}

// MARK: - Engine

public enum HealthEngine {

    /// Builds a health report for a drive. Read-only, safe on any drive.
    /// Tries the built-in NVMe interface, then smartmontools (if installed),
    /// then the basic macOS SMART verdict.
    public static func report(for drive: DriveInfo) -> HealthReport {
        if drive.isNVMeSMARTCapable, let r = nvmeReport(bsd: drive.bsdName) { return r }
        if drive.isATASMARTCapable, let r = ataReport(bsd: drive.bsdName) { return r }
        if let path = smartctlPath(), let r = smartctlReport(bsd: drive.bsdName, smartctl: path) { return r }
        return fallbackReport(for: drive)
    }

    /// Lightweight temperature-only refresh for live monitoring.
    public static func temperature(for drive: DriveInfo) -> Int? {
        if drive.isNVMeSMARTCapable { return readNVMe(bsd: drive.bsdName)?.0.temperatureC }
        if drive.isATASMARTCapable, let (attrs, _) = readATA(bsd: drive.bsdName) { return ATASMARTParser.temperature(attrs) }
        return nil
    }

    static func readNVMe(bsd: String) -> (NVMeHealthLog, NVMeIdentify?)? {
        var smart = [UInt8](repeating: 0, count: 512)
        var ident = [UInt8](repeating: 0, count: 4096)
        var identOK: Int32 = 0
        var ioret: Int32 = 0
        let rc = smart.withUnsafeMutableBufferPointer { s in
            ident.withUnsafeMutableBufferPointer { i in
                dh_nvme_read(bsd, s.baseAddress, i.baseAddress, &identOK, &ioret)
            }
        }
        guard rc == DH_OK else { return nil }
        return (NVMeHealthLog(bytes: smart), identOK == 1 ? NVMeIdentify(bytes: ident) : nil)
    }

    static func nvmeReport(bsd: String) -> HealthReport? {
        guard let (log, ident) = readNVMe(bsd: bsd) else { return nil }
        var r = HealthReport()
        r.source = .nvme
        fill(&r, from: log, warnTempK: ident?.warningTempK ?? 0)
        if let ident {
            r.model = ident.model; r.serial = ident.serial; r.firmware = ident.firmware
            if ident.criticalTempK > 0 { r.rows.append(.init(label: "Critical temperature", value: "\(ident.criticalTempK - 273) °C")) }
        }
        return r
    }

    static func fill(_ r: inout HealthReport, from log: NVMeHealthLog, warnTempK: Int) {
        let warnC = warnTempK > 0 ? warnTempK - 273 : nil
        let (score, status, factors) = HealthScoring.evaluate(nvme: log, warnTempC: warnC)
        r.score = score; r.status = status; r.factors = factors
        r.temperatureC = log.temperatureC
        r.temperatureWarnC = warnC
        r.powerOnHours = Int64(log.powerOnHours)
        r.powerCycles = Int64(log.powerCycles)
        r.unsafeShutdowns = Int64(log.unsafeShutdowns)
        r.bytesRead = log.bytesRead
        r.bytesWritten = log.bytesWritten
        r.mediaErrors = Int64(log.mediaErrors)
        r.availableSparePercent = log.availableSpare
        r.percentUsed = log.percentUsed

        let cw = log.criticalWarning
        r.rows = [
            .init(label: "Critical warning", value: cw == 0 ? "None (0x00)" : String(format: "0x%02X", cw)),
            .init(label: "Temperature", value: log.temperatureC.map { "\($0) °C" } ?? "—"),
            .init(label: "Available spare", value: "\(log.availableSpare)%"),
            .init(label: "Spare threshold", value: "\(log.spareThreshold)%"),
            .init(label: "Percentage used", value: "\(log.percentUsed)%"),
            .init(label: "Data read", value: ByteFormat.string(Int64(min(log.bytesRead, 9e18)), digits: 2)),
            .init(label: "Data written", value: ByteFormat.string(Int64(min(log.bytesWritten, 9e18)), digits: 2)),
            .init(label: "Host read commands", value: grouped(log.hostReadCommands)),
            .init(label: "Host write commands", value: grouped(log.hostWriteCommands)),
            .init(label: "Controller busy time", value: "\(grouped(log.controllerBusyMinutes)) min"),
            .init(label: "Power cycles", value: grouped(log.powerCycles)),
            .init(label: "Power-on hours", value: grouped(log.powerOnHours)),
            .init(label: "Unsafe shutdowns", value: grouped(log.unsafeShutdowns)),
            .init(label: "Media & data integrity errors", value: grouped(log.mediaErrors)),
            .init(label: "Error log entries", value: grouped(log.errorLogEntries)),
            .init(label: "Warning temp. time", value: "\(log.warningTempMinutes) min"),
            .init(label: "Critical temp. time", value: "\(log.criticalTempMinutes) min"),
        ]
        for (i, k) in log.sensorTemperaturesK.enumerated() {
            r.rows.append(.init(label: "Temperature sensor \(i + 1)", value: "\(k - 273) °C"))
        }
        if let w = warnC { r.rows.append(.init(label: "Warning temperature", value: "\(w) °C")) }
    }

    static func grouped(_ v: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }

    // MARK: smartmontools (optional)

    public static func smartctlPath() -> String? {
        ["/opt/homebrew/bin/smartctl", "/usr/local/bin/smartctl", "/opt/local/bin/smartctl", "/usr/local/sbin/smartctl"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func smartctlReport(bsd: String, smartctl: String) -> HealthReport? {
        guard let data = run(smartctl, ["-a", "-j", "/dev/\(bsd)"], timeout: 15),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return parseSmartctl(json)
    }

    public static func parseSmartctl(_ json: [String: Any]) -> HealthReport? {
        let passed = (json["smart_status"] as? [String: Any])?["passed"] as? Bool
        var r = HealthReport()
        r.source = .smartctl
        r.model = json["model_name"] as? String
        r.serial = json["serial_number"] as? String
        r.firmware = json["firmware_version"] as? String

        func num(_ any: Any?) -> Double? { (any as? NSNumber)?.doubleValue }

        if let n = json["nvme_smart_health_information_log"] as? [String: Any] {
            var log = NVMeHealthLog()
            log.criticalWarning = UInt8(num(n["critical_warning"]) ?? 0)
            log.temperatureK = Int(num(n["temperature"]) ?? -273) + 273
            log.availableSpare = Int(num(n["available_spare"]) ?? 100)
            log.spareThreshold = Int(num(n["available_spare_threshold"]) ?? 0)
            log.percentUsed = Int(num(n["percentage_used"]) ?? 0)
            log.dataUnitsRead = num(n["data_units_read"]) ?? 0
            log.dataUnitsWritten = num(n["data_units_written"]) ?? 0
            log.hostReadCommands = num(n["host_reads"]) ?? 0
            log.hostWriteCommands = num(n["host_writes"]) ?? 0
            log.controllerBusyMinutes = num(n["controller_busy_time"]) ?? 0
            log.powerCycles = num(n["power_cycles"]) ?? 0
            log.powerOnHours = num(n["power_on_hours"]) ?? 0
            log.unsafeShutdowns = num(n["unsafe_shutdowns"]) ?? 0
            log.mediaErrors = num(n["media_errors"]) ?? 0
            log.errorLogEntries = num(n["num_err_log_entries"]) ?? 0
            log.warningTempMinutes = Int(num(n["warning_temp_time"]) ?? 0)
            log.criticalTempMinutes = Int(num(n["critical_comp_time"]) ?? 0)
            fill(&r, from: log, warnTempK: 0)
            if passed == false {
                r.status = .bad; r.score = min(r.score ?? 0, 5)
                r.factors.append(HealthFactor(title: "SMART overall test: FAILED", detail: "The drive predicts its own failure.", severity: .bad))
            }
            return r
        }

        guard let table = (json["ata_smart_attributes"] as? [String: Any])?["table"] as? [[String: Any]] else {
            if let passed {
                r.status = passed ? .good : .bad
                r.score = nil
                r.note = passed ? "SMART overall test passed. This drive reports no detailed attributes." : "SMART overall test FAILED."
                return r
            }
            return nil
        }
        let attrs: [ATAAttribute] = table.compactMap { a in
            guard let id = num(a["id"]) else { return nil }
            let raw = a["raw"] as? [String: Any]
            return ATAAttribute(id: Int(id), name: (a["name"] as? String ?? "").replacingOccurrences(of: "_", with: " "),
                                value: Int(num(a["value"]) ?? 0), worst: Int(num(a["worst"]) ?? 0),
                                threshold: Int(num(a["thresh"]) ?? 0), raw: Int64(num(raw?["value"]) ?? 0),
                                rawString: raw?["string"] as? String ?? "")
        }
        let (score, status, factors) = HealthScoring.evaluate(ata: attrs, passed: passed)
        r.score = score; r.status = status; r.factors = factors
        r.temperatureC = (json["temperature"] as? [String: Any]).flatMap { num($0["current"]) }.map(Int.init)
        r.powerOnHours = (json["power_on_time"] as? [String: Any]).flatMap { num($0["hours"]) }.map(Int64.init)
        r.powerCycles = num(json["power_cycle_count"]).map(Int64.init)
        if let lbas = attrs.first(where: { $0.id == 241 })?.raw { r.bytesWritten = Double(lbas) * 512 }
        if let lbas = attrs.first(where: { $0.id == 242 })?.raw { r.bytesRead = Double(lbas) * 512 }
        r.attributes = attrs
        r.rows = []
        return r
    }

    // MARK: Fallback

    static func fallbackReport(for drive: DriveInfo) -> HealthReport {
        var r = HealthReport()
        if !drive.isMediaWritable {
            // No SMART, but the device itself says it can no longer be written to.
            let sd = drive.isCardMedia
            r.status = sd ? .caution : .bad
            r.factors = [HealthFactor(
                title: sd ? "Card is write-protected" : "Drive has locked itself read-only",
                detail: drive.writeProtectionText,
                severity: sd ? .caution : .bad)]
            r.headline = sd ? "This card is write-protected" : "Locked read-only: it can't save new files"
            r.note = sd
                ? "The card reports write protection. Check the lock switch on its side. If the switch isn't on, the card has likely failed."
                : "The drive's controller reports that it's write-protected. Flash drives do this when they wear out or fail, to protect the data already on them. You can still copy files off it. Try a different USB port to rule out a loose connection. If it stays read-only, it's permanent (many brands, including SanDisk, cover this under warranty)."
            return r
        }
        let smartStatus = diskutilSMARTStatus(bsd: drive.bsdName)
        switch smartStatus {
        case "Verified":
            r.source = .diskutil
            r.status = .good
            r.note = "macOS reports SMART status \u{201C}Verified\u{201D}. Detailed health data isn't available for this connection."
        case "Failing":
            r.source = .diskutil
            r.status = .bad
            r.score = 5
            r.factors = [HealthFactor(title: "SMART status: Failing", detail: "macOS reports that this drive is failing. Back up now.", severity: .bad)]
        default:
            r.source = .none
            r.status = .unknown
            if drive.isCardMedia || drive.bus == .usb || drive.isRemovableMedia {
                r.note = "USB flash drives, SD cards and most USB enclosures don't report health (SMART) data to macOS. Use Fake Check and Surface Scan to test this device."
            } else {
                r.note = "This drive doesn't report health data over its current connection. Surface Scan can still check it for unreadable or slow areas."
            }
            if smartctlPath() == nil, drive.bus == .usb, !drive.isRemovableMedia {
                r.note! += " For USB hard drives and SSDs, installing smartmontools (brew install smartmontools) can unlock SMART data with some enclosures."
            }
        }
        return r
    }

    static func diskutilSMARTStatus(bsd: String) -> String? {
        guard let data = run("/usr/sbin/diskutil", ["info", "-plist", bsd], timeout: 10),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return plist["SMARTStatus"] as? String
    }

    /// Runs a tool and returns stdout, or nil on launch failure / timeout.
    static func run(_ path: String, _ args: [String], timeout: TimeInterval) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let deadline = DispatchTime.now() + timeout
        DispatchQueue.global().asyncAfter(deadline: deadline) { if p.isRunning { p.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return data.isEmpty ? nil : data
    }
}
