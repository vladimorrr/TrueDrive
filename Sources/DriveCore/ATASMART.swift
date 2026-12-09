// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import CDriveKit
import Foundation

/// Parses the classic 512-byte ATA SMART data + thresholds pages
/// (30 attribute slots of 12 bytes each, starting at offset 2).
public enum ATASMARTParser {
    public static func attributes(data: [UInt8], thresholds: [UInt8]?) -> [ATAAttribute] {
        guard data.count >= 362 else { return [] }
        var thresh: [Int: Int] = [:]
        if let t = thresholds, t.count >= 362 {
            for i in 0..<30 {
                let o = 2 + i * 12
                if t[o] != 0 { thresh[Int(t[o])] = Int(t[o + 1]) }
            }
        }
        var out: [ATAAttribute] = []
        for i in 0..<30 {
            let o = 2 + i * 12
            let id = Int(data[o])
            guard id != 0 else { continue }
            var raw: Int64 = 0
            for k in 0..<6 { raw |= Int64(data[o + 5 + k]) << (8 * Int64(k)) }
            out.append(ATAAttribute(id: id, name: name(for: id), value: Int(data[o + 3]), worst: Int(data[o + 4]),
                                    threshold: thresh[id] ?? 0, raw: raw, rawString: rawString(id: id, raw: raw)))
        }
        return out
    }

    /// Temperature attributes pack min/max into the upper bytes; the current
    /// value is the low byte.
    static func rawString(id: Int, raw: Int64) -> String {
        if id == 194 || id == 190 { return "\(raw & 0xFF) °C" }
        if id == 9 { return "\(raw & 0xFFFF_FFFF) h" }
        return "\(raw)"
    }

    public static func temperature(_ attrs: [ATAAttribute]) -> Int? {
        for id in [194, 190] {
            if let a = attrs.first(where: { $0.id == id }) {
                let t = Int(a.raw & 0xFF)
                if t > 0 && t < 120 { return t }
            }
        }
        return nil
    }

    public static func name(for id: Int) -> String {
        names[id] ?? "Vendor Specific"
    }

    static let names: [Int: String] = [
        1: "Raw Read Error Rate", 2: "Throughput Performance", 3: "Spin-Up Time", 4: "Start/Stop Count",
        5: "Reallocated Sectors Count", 7: "Seek Error Rate", 8: "Seek Time Performance", 9: "Power-On Hours",
        10: "Spin Retry Count", 11: "Calibration Retry Count", 12: "Power Cycle Count",
        13: "Soft Read Error Rate", 22: "Current Helium Level", 160: "Uncorrectable Sector Count",
        161: "Valid Spare Blocks", 163: "Initial Bad Blocks", 164: "Total Erase Count",
        165: "Max Erase Count", 166: "Min Erase Count", 167: "Average Erase Count",
        168: "Max NAND Erase Count Spec", 169: "Remaining Life Percentage", 170: "Available Reserved Space",
        171: "Program Fail Count", 172: "Erase Fail Count", 173: "Wear Leveling Count",
        174: "Unexpected Power Loss Count", 175: "Power Loss Protection Failure", 176: "Erase Fail Count",
        177: "Wear Range Delta / Wear Leveling", 179: "Used Reserved Block Count Total",
        180: "Unused Reserved Block Count Total", 181: "Program Fail Count Total", 182: "Erase Fail Count Total",
        183: "SATA Downshift Error Count", 184: "End-to-End Error", 187: "Reported Uncorrectable Errors",
        188: "Command Timeout", 189: "High Fly Writes", 190: "Airflow Temperature",
        191: "G-Sense Error Rate", 192: "Power-Off Retract Count", 193: "Load Cycle Count",
        194: "Temperature", 195: "Hardware ECC Recovered", 196: "Reallocation Event Count",
        197: "Current Pending Sector Count", 198: "Offline Uncorrectable Sector Count",
        199: "UltraDMA CRC Error Count", 200: "Multi-Zone Error Rate", 201: "Soft Read Error Rate",
        202: "Percent Lifetime Remaining", 206: "Flying Height", 210: "RAID Recovery Error",
        220: "Disk Shift", 222: "Loaded Hours", 223: "Load Retry Count", 225: "Host Writes (32 MiB)",
        226: "Workload Media Wear", 227: "Workload Host Reads", 228: "Workload Timer",
        230: "Drive Life Protection Status", 231: "SSD Life Left", 232: "Available Reserved Space",
        233: "Media Wearout Indicator", 234: "Average/Max Erase Count", 235: "Good Block / System Free Count",
        240: "Head Flying Hours", 241: "Total LBAs Written", 242: "Total LBAs Read",
        243: "Total LBAs Written Expanded", 244: "Total LBAs Read Expanded", 246: "Total Host Sector Writes",
        247: "Host Program Page Count", 248: "Background Program Page Count", 249: "NAND Writes (1 GiB)",
        250: "Read Error Retry Rate", 251: "Minimum Spares Remaining", 252: "Newly Added Bad Flash Block",
        254: "Free Fall Protection",
    ]
}

extension HealthEngine {
    static func ataReport(bsd: String) -> HealthReport? {
        guard let (attrs, failing) = readATA(bsd: bsd), !attrs.isEmpty else { return nil }
        var r = HealthReport()
        r.source = .ata
        let (score, status, factors) = HealthScoring.evaluate(ata: attrs, passed: !failing)
        r.score = score; r.status = status; r.factors = factors
        r.temperatureC = ATASMARTParser.temperature(attrs)
        if let a = attrs.first(where: { $0.id == 9 }) { r.powerOnHours = a.raw & 0xFFFF_FFFF }
        if let a = attrs.first(where: { $0.id == 12 }) { r.powerCycles = a.raw }
        if let a = attrs.first(where: { $0.id == 174 || $0.id == 192 }) { r.unsafeShutdowns = a.raw }
        if let a = attrs.first(where: { $0.id == 241 }) { r.bytesWritten = Double(a.raw) * 512 }
        if let a = attrs.first(where: { $0.id == 242 }) { r.bytesRead = Double(a.raw) * 512 }
        if let a = attrs.first(where: { $0.id == 5 }) { r.mediaErrors = a.raw }
        r.attributes = attrs
        r.rows = [.init(label: "SMART overall verdict", value: failing ? "FAILING" : "Passed")]
        return r
    }

    static func readATA(bsd: String) -> ([ATAAttribute], Bool)? {
        var data = [UInt8](repeating: 0, count: 512)
        var th = [UInt8](repeating: 0, count: 512)
        var thOK: Int32 = 0, exceeded: Int32 = 0, ioret: Int32 = 0
        let rc = data.withUnsafeMutableBufferPointer { d in
            th.withUnsafeMutableBufferPointer { t in
                dh_ata_read(bsd, d.baseAddress, t.baseAddress, &thOK, &exceeded, &ioret)
            }
        }
        guard rc == DH_OK else { return nil }
        return (ATASMARTParser.attributes(data: data, thresholds: thOK == 1 ? th : nil), exceeded == 1)
    }
}
