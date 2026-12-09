// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import Foundation

/// Something on a drive that makes erasing or writing to it dangerous.
public enum SystemContent: String, Codable, Sendable {
    case macOS, windows, linux, timeMachine

    public var label: String {
        switch self {
        case .macOS: return "a macOS installation"
        case .windows: return "a Windows installation"
        case .linux: return "Linux partitions"
        case .timeMachine: return "a Time Machine backup"
        }
    }
}

enum SystemDetector {
    static let windowsRecovery = "DE94BBA4-06D1-4D40-A16A-BFD50179D6AC"
    static let linuxTypes: Set<String> = [
        "0FC63DAF-8483-4772-8E79-3D69D8477DE4", // Linux filesystem data
        "4F68BCE3-E8CD-4DB1-96E7-FBCAF984B709", // root (x86-64)
        "B921B045-1DF0-41C3-AF44-4C6F280D3FAE", // root (arm64)
        "44479540-F297-41B2-9AF7-D131D5F0458A", // root (x86)
        "0657FD6D-A4AB-43C4-84E5-0933C84B4F4F", // swap
        "E6D6D379-F507-44C2-A23C-238F2A3DF928", // LVM
        "LINUX", "LINUX_SWAP", "LINUX_LVM",
    ]

    static func detect(drive: DriveInfo, partitionContents: [String], backupMounts: Set<String>) -> [SystemContent] {
        var found: [SystemContent] = []
        func add(_ c: SystemContent) { if !found.contains(c) { found.append(c) } }
        let fm = FileManager.default

        for v in drive.volumes where !v.isBoot {
            let root = v.mountPath as NSString
            if fm.fileExists(atPath: root.appendingPathComponent("System/Library/CoreServices/SystemVersion.plist")) { add(.macOS) }
            if fm.fileExists(atPath: root.appendingPathComponent("Windows/System32")) { add(.windows) }
            if fm.fileExists(atPath: root.appendingPathComponent("Backups.backupdb")) || backupMounts.contains(v.mountPath) { add(.timeMachine) }
        }
        for c in partitionContents.map({ $0.uppercased() }) {
            if c == windowsRecovery { add(.windows) }
            if linuxTypes.contains(c) { add(.linux) }
        }
        return found
    }

    /// Informational labels (not protected): installer and boot media.
    static func mediaLabels(drive: DriveInfo) -> [String] {
        var labels: [String] = []
        let fm = FileManager.default
        for v in drive.volumes where !v.isBoot {
            let root = v.mountPath as NSString
            func has(_ p: String) -> Bool { fm.fileExists(atPath: root.appendingPathComponent(p)) }
            if has("DCIM") { labels.append("Camera card") }
            if has("sources/install.wim") || has("sources/install.esd") || has("sources/install.swm") { labels.append("Windows installer") }
            if let items = try? fm.contentsOfDirectory(atPath: v.mountPath),
                    items.contains(where: { $0.hasPrefix("Install macOS") && $0.hasSuffix(".app") }) { labels.append("macOS installer") }
            else if has("casper") || has("live/filesystem.squashfs") || has("isolinux") || has("boot/grub") { labels.append("Linux live USB") }
        }
        return Array(Set(labels)).sorted()
    }
}

/// User-adjustable safety switches. The drive running macOS is protected no matter what.
public struct SafetyPolicy: Sendable {
    public var protectInternal: Bool
    public var protectSystems: Bool
    public init(protectInternal: Bool = true, protectSystems: Bool = true) {
        self.protectInternal = protectInternal
        self.protectSystems = protectSystems
    }
}

extension DriveInfo {
    /// Why writing to / erasing this drive is blocked, or nil if it's allowed.
    public func writeBlock(policy: SafetyPolicy) -> String? {
        if containsBootVolume {
            return "This drive is running macOS right now. It is always protected and can't be erased or written to."
        }
        if isVirtual {
            return "Disk images are files stored on another drive, so writing tests and erasing are turned off."
        }
        if !isMediaWritable { return writeProtectionText }
        if policy.protectInternal && isInternal && !isRemovableMedia {
            return "This is an internal drive. Writing tests and erasing are turned off (Settings › Safety)."
        }
        if policy.protectSystems, let s = systemContents.first {
            return "This drive contains \(s.label), so it's protected from being written to or erased by accident (Settings › Safety)."
        }
        return nil
    }
}
