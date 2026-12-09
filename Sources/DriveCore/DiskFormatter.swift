// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import Foundation

public enum FileSystemChoice: String, CaseIterable, Codable, Sendable, Identifiable {
    case exfat, fat32, apfs, hfs
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .exfat: return "exFAT"
        case .fat32: return "FAT32 (MS-DOS)"
        case .apfs: return "APFS"
        case .hfs: return "Mac OS Extended (Journaled)"
        }
    }

    public var detail: String {
        switch self {
        case .exfat: return "Works with Mac, Windows, Linux, cameras and most TVs. Best for drives over 32 GB."
        case .fat32: return "Works with almost everything, including older devices. Files can't be larger than 4 GB."
        case .apfs: return "Mac only. Best for SSDs used with Macs."
        case .hfs: return "Mac only. For older Macs and hard drives."
        }
    }

    var diskutilName: String {
        switch self {
        case .exfat: return "ExFAT"
        case .fat32: return "MS-DOS FAT32"
        case .apfs: return "APFS"
        case .hfs: return "JHFS+"
        }
    }

    public var maxNameLength: Int {
        switch self {
        case .fat32: return 11
        case .exfat: return 15
        case .apfs, .hfs: return 32
        }
    }

    public var needsGUID: Bool { self == .apfs }
}

public enum PartitionScheme: String, CaseIterable, Codable, Sendable, Identifiable {
    case mbr, gpt
    public var id: String { rawValue }
    public var title: String { self == .mbr ? "Master Boot Record" : "GUID Partition Map" }
    public var detail: String {
        self == .mbr ? "Best compatibility with cameras, TVs, cars and Windows." : "Modern layout. Required for APFS and drives over 2 TB."
    }
    var diskutilName: String { self == .mbr ? "MBR" : "GPT" }
}

/// Erasing, shrinking (fake-drive fix) and ejecting, via Apple's `diskutil`.
/// Every destructive call re-checks the drive's identity and the safety policy
/// immediately before running, so a renumbered or swapped disk is never touched.
public enum DiskFormatter {

    public static func recommendedFileSystem(forBytes bytes: Int64) -> FileSystemChoice {
        bytes <= 34_000_000_000 ? .fat32 : .exfat // SD card standard: SDHC (≤32 GB) = FAT32, SDXC = exFAT
    }

    /// MBR for flash media (SD cards must use MBR per the SD standard; cameras,
    /// TVs, car stereos and Windows' own format of USB sticks use it too).
    /// GUID for Mac file systems, drives over 2 TB, and external SSDs/HDDs.
    public static func recommendedScheme(for fs: FileSystemChoice, drive: DriveInfo) -> PartitionScheme {
        if fs == .apfs || fs == .hfs || drive.sizeBytes > 2_000_000_000_000 { return .gpt }
        if drive.isCardMedia || drive.isRemovableMedia { return .mbr }
        return .gpt
    }

    /// Letters, digits, space, - and _ only; FAT32 labels are upper-case.
    public static func sanitizeName(_ name: String, for fs: FileSystemChoice) -> String {
        var out = String(name.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == " " || $0 == "-" || $0 == "_"
        })
        if fs == .fat32 { out = out.uppercased() }
        out = String(out.prefix(fs.maxNameLength)).trimmingCharacters(in: .whitespaces)
        return out.isEmpty ? (fs == .fat32 ? "UNTITLED" : "Untitled") : out
    }

    public static func suggestedName(for drive: DriveInfo, fs: FileSystemChoice) -> String {
        let source = drive.vendor.isEmpty ? (drive.model.split(separator: " ").first.map(String.init) ?? "") : drive.vendor
        return sanitizeName(source.isEmpty ? "Untitled" : source, for: fs)
    }

    // MARK: Actions

    public static func erase(_ drive: DriveInfo, fileSystem fs: FileSystemChoice, scheme: PartitionScheme,
                             name: String, policy: SafetyPolicy, output: @escaping (String) -> Void) throws {
        let fresh = try revalidate(drive, policy: policy)
        let scheme = fs.needsGUID ? .gpt : scheme
        if fs == .fat32 && fresh.sizeBytes > 2_199_000_000_000 { throw DriveError("FAT32 can't be used on drives larger than 2 TB. Choose exFAT.") }
        try runDiskutil(["eraseDisk", fs.diskutilName, sanitizeName(name, for: fs), scheme.diskutilName, "/dev/\(fresh.bsdName)"], output: output)
    }

    /// Repartitions a fake drive so only its real, working capacity is used.
    /// MBR is used on purpose: GPT keeps a backup header at the very end of the
    /// disk, which on a fake drive wraps around and corrupts the start.
    public static func shrink(_ drive: DriveInfo, toBytes bytes: Int64, fileSystem fs: FileSystemChoice,
                              name: String, policy: SafetyPolicy, output: @escaping (String) -> Void) throws {
        guard fs == .fat32 || fs == .exfat else { throw DriveError("Use FAT32 or exFAT for a repaired drive.") }
        let fresh = try revalidate(drive, policy: policy)
        let mib: Int64 = 1 << 20
        let size = bytes / mib * mib
        guard size >= 64 * mib, size < fresh.sizeBytes else { throw DriveError("The working capacity is too small to create a usable partition.") }
        try runDiskutil(["partitionDisk", "/dev/\(fresh.bsdName)", "2", "MBR",
                         fs.diskutilName, sanitizeName(name, for: fs), "\(size)B",
                         "Free Space", "UNUSED", "R"], output: output)
    }

    /// Non-destructive file system repair (Disk Utility "First Aid").
    public static func repair(_ volume: VolumeInfo, on drive: DriveInfo, policy: SafetyPolicy, output: @escaping (String) -> Void) throws {
        let fresh = try revalidate(drive, policy: policy)
        guard volume.bsdName.range(of: #"^disk[0-9]+s[0-9]+$"#, options: .regularExpression) != nil,
              volume.bsdName.hasPrefix(fresh.bsdName + "s") else { throw DriveError("Invalid volume.") }
        try runDiskutil(["repairVolume", "/dev/\(volume.bsdName)"], output: output)
    }

    public static func eject(_ drive: DriveInfo) throws {
        guard drive.isExternal, !drive.containsBootVolume, SurfaceScanner.isValidWholeDisk(drive.bsdName) else {
            throw DriveError("This drive can't be ejected.")
        }
        try runDiskutil(["eject", "/dev/\(drive.bsdName)"], output: { _ in })
    }

    /// Re-reads the drive list and refuses unless the same physical drive is
    /// still at this disk number and the policy still allows writing to it.
    static func revalidate(_ drive: DriveInfo, policy: SafetyPolicy) throws -> DriveInfo {
        guard SurfaceScanner.isValidWholeDisk(drive.bsdName) else { throw DriveError("Invalid disk.") }
        guard let fresh = DiskEnumerator.listDrives(includeDiskImages: true).first(where: { $0.bsdName == drive.bsdName }),
              fresh.model == drive.model, fresh.serial == drive.serial, fresh.sizeBytes == drive.sizeBytes else {
            throw DriveError("The drive was disconnected or changed. Nothing was erased.")
        }
        if fresh.bsdName == DiskEnumerator.bootPhysicalDisk() {
            throw DriveError("This drive is running macOS. Nothing was erased.")
        }
        if let reason = fresh.writeBlock(policy: policy) { throw DriveError(reason + " Nothing was erased.") }
        return fresh
    }

    /// Runs diskutil, streaming its progress lines. Falls back to the standard
    /// macOS administrator prompt only if macOS denies permission.
    static func runDiskutil(_ args: [String], output: @escaping (String) -> Void) throws {
        let (status, text) = launch("/usr/sbin/diskutil", args, output: output)
        if status == 0 { return }
        let lower = text.lowercased()
        if lower.contains("permission") || lower.contains("not permitted") || lower.contains("-69877") {
            output("Asking for administrator permission…")
            let quoted = (["/usr/sbin/diskutil"] + args).map { "quoted form of " + appleScriptLiteral($0) }.joined(separator: " & \" \" & ")
            let script = "do shell script \(quoted) with prompt \"TrueDrive needs administrator permission to change this drive.\" with administrator privileges"
            let (s2, t2) = launch("/usr/bin/osascript", ["-e", script], output: output)
            if s2 == 0 { return }
            throw DriveError(t2.contains("-128") ? "Cancelled. Nothing was changed." : lastLine(t2))
        }
        throw DriveError(lastLine(text))
    }

    static func appleScriptLiteral(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    static func lastLine(_ text: String) -> String {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return lines.last(where: { $0.lowercased().contains("error") }) ?? lines.last ?? "diskutil failed."
    }

    static func launch(_ path: String, _ args: [String], output: @escaping (String) -> Void) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        let lock = NSLock()
        var all = ""
        var partial = ""
        pipe.fileHandleForReading.readabilityHandler = { h in
            let chunk = String(decoding: h.availableData, as: UTF8.self)
            lock.lock()
            all += chunk
            partial += chunk
            var lines: [String] = []
            while let r = partial.rangeOfCharacter(from: .newlines) {
                lines.append(String(partial[..<r.lowerBound]))
                partial = String(partial[r.upperBound...])
            }
            lock.unlock()
            for l in lines where !l.trimmingCharacters(in: .whitespaces).isEmpty { output(l) }
        }
        do { try p.run() } catch { return (-1, "Couldn't run \(path)") }
        p.waitUntilExit()
        pipe.fileHandleForReading.readabilityHandler = nil
        let rest = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        lock.lock(); all += rest; partial += rest; let tail = partial; lock.unlock()
        if !tail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { output(tail.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return (p.terminationStatus, all)
    }
}

extension CapacityResult {
    /// Partition size for the fake-drive fix: the verified working capacity,
    /// never past the first failure, minus a 5% (min. 64 MB) safety margin.
    public var safeFixBytes: Int64 {
        var real = estimatedRealBytes
        if let f = firstBadOffset, f > 0 { real = min(real, usedBeforeBytes + f) }
        let margin = max(real / 20, 64 << 20)
        return max(0, (real - margin) / (1 << 20) * (1 << 20))
    }
}
