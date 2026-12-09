// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import Foundation

/// How a drive is attached to the Mac.
public enum DriveBus: String, Codable, Sendable {
    case appleFabric, pcie, sata, usb, thunderbolt, sdCard, diskImage, other

    public var label: String {
        switch self {
        case .appleFabric: return "Apple NVMe"
        case .pcie: return "PCIe / NVMe"
        case .sata: return "SATA"
        case .usb: return "USB"
        case .thunderbolt: return "Thunderbolt"
        case .sdCard: return "SD Card"
        case .diskImage: return "Disk Image"
        case .other: return "Other"
        }
    }
}

/// A mounted file system that lives on a physical drive.
public struct VolumeInfo: Identifiable, Hashable, Codable, Sendable {
    public var id: String { bsdName }
    public let bsdName: String
    public let name: String
    public let mountPath: String
    public let fileSystem: String
    public let totalBytes: Int64
    public let freeBytes: Int64
    public let isReadOnly: Bool
    public let isBoot: Bool

    public init(bsdName: String, name: String, mountPath: String, fileSystem: String,
                totalBytes: Int64, freeBytes: Int64, isReadOnly: Bool, isBoot: Bool) {
        self.bsdName = bsdName; self.name = name; self.mountPath = mountPath
        self.fileSystem = fileSystem; self.totalBytes = totalBytes; self.freeBytes = freeBytes
        self.isReadOnly = isReadOnly; self.isBoot = isBoot
    }
}

/// A physical (whole) drive: internal SSD, USB stick, SD card, external disk…
public struct DriveInfo: Identifiable, Hashable, Codable, Sendable {
    public var id: String { bsdName }
    public let bsdName: String
    public let model: String
    public let vendor: String
    public let revision: String
    public let serial: String
    public let sizeBytes: Int64
    public let blockSize: Int
    public let bus: DriveBus
    public let isInternal: Bool
    public let isRemovableMedia: Bool
    public let isEjectable: Bool
    public let isVirtual: Bool
    public let isSolidState: Bool?
    public let isNVMeSMARTCapable: Bool
    public var isATASMARTCapable: Bool = false
    /// False when the device itself reports write protection (worn-out flash, SD lock switch).
    public var isMediaWritable: Bool = true
    /// Operating systems or backups found on the drive (used by the safety policy).
    public var systemContents: [SystemContent] = []
    /// Negotiated USB link speed (IOUSBHost "Device Speed": 0 low … 5 SuperSpeed+ 20 Gb/s).
    public var usbLinkSpeed: Int?
    /// Informational labels such as "Windows installer".
    public var mediaLabels: [String] = []
    public var volumes: [VolumeInfo]
    public var containsBootVolume: Bool

    public init(bsdName: String, model: String, vendor: String, revision: String, serial: String,
                sizeBytes: Int64, blockSize: Int, bus: DriveBus, isInternal: Bool,
                isRemovableMedia: Bool, isEjectable: Bool, isVirtual: Bool, isSolidState: Bool?,
                isNVMeSMARTCapable: Bool, volumes: [VolumeInfo], containsBootVolume: Bool) {
        self.bsdName = bsdName; self.model = model; self.vendor = vendor; self.revision = revision
        self.serial = serial; self.sizeBytes = sizeBytes; self.blockSize = blockSize; self.bus = bus
        self.isInternal = isInternal; self.isRemovableMedia = isRemovableMedia
        self.isEjectable = isEjectable; self.isVirtual = isVirtual; self.isSolidState = isSolidState
        self.isNVMeSMARTCapable = isNVMeSMARTCapable; self.volumes = volumes
        self.containsBootVolume = containsBootVolume
    }

    public var displayName: String {
        let m = model.trimmingCharacters(in: .whitespaces)
        let v = vendor.trimmingCharacters(in: .whitespaces)
        if m.isEmpty && v.isEmpty { return volumes.first?.name ?? bsdName }
        if v.isEmpty || m.lowercased().hasPrefix(v.lowercased()) { return m.isEmpty ? v : m }
        return "\(v) \(m)"
    }

    public var hasNativeSMART: Bool { isNVMeSMARTCapable || isATASMARTCapable }

    /// Stable identity across re-plugs and disk renumbering.
    public var key: String { serial.isEmpty ? "\(model)|\(sizeBytes)|\(bsdName)" : "\(model)|\(serial)|\(sizeBytes)" }

    /// SD / microSD / CF cards, in the built-in slot or a USB card reader.
    public var isCardMedia: Bool {
        if bus == .sdCard { return true }
        let text = "\(vendor) \(model)"
        return text.range(of: #"(?i)(\b(sd|sdhc|sdxc|microsd|mmc|cf|cfexpress|xqd)\b|card ?reader|multi-?card|cardreader)"#,
                          options: .regularExpression) != nil
    }

    public var writeProtectionText: String {
        isCardMedia
            ? "This card is write-protected. Slide the lock switch on the side of the SD card away from \u{201C}Lock\u{201D}, then reconnect it."
            : "This drive reports itself as write-protected, so nothing can be written or erased. Flash drives lock themselves read-only when they wear out or fail. Your files can still be copied off it."
    }

    public var linkSpeedLabel: String? {
        switch usbLinkSpeed {
        case 0: return "USB 1.0 (1.5 Mb/s)"
        case 1: return "USB 1.1 (12 Mb/s)"
        case 2: return "USB 2.0 (480 Mb/s)"
        case 3: return "USB 3 · 5 Gb/s"
        case 4: return "USB 3 · 10 Gb/s"
        case 5: return "USB 3 · 20 Gb/s"
        default: return nil
        }
    }

    /// True when the USB link (not the drive) limits speed to USB 2.0 or slower.
    public var isSlowLink: Bool { (usbLinkSpeed ?? 99) <= 2 }

    public var isExternal: Bool { !isInternal || isRemovableMedia }

    /// Volumes the write tests may use.
    public var writableVolumes: [VolumeInfo] { volumes.filter { !$0.isReadOnly && !$0.isBoot } }

    public var symbolName: String {
        if isCardMedia { return "sdcard" }
        switch bus {
        case .sdCard: return "sdcard"
        case .diskImage: return "opticaldiscdrive"
        case .appleFabric, .pcie, .sata: return isInternal ? "internaldrive" : "externaldrive"
        case .usb: return isRemovableMedia ? "mediastick" : "externaldrive"
        default: return isInternal ? "internaldrive" : "externaldrive"
        }
    }
}

public enum ByteFormat {
    /// Decimal units, matching how drives are marketed (1 GB = 10^9 bytes) and how Finder shows sizes.
    public static func string(_ bytes: Int64, digits: Int = 1) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var v = Double(bytes)
        var i = 0
        while abs(v) >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
        if i == 0 { return "\(bytes) B" }
        return String(format: "%.\(v >= 100 ? 0 : digits)f %@", v, units[i])
    }

    public static func speed(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond.isFinite, bytesPerSecond > 0 else { return "—" }
        let mb = bytesPerSecond / 1_000_000
        if mb >= 1000 { return String(format: "%.2f GB/s", mb / 1000) }
        if mb >= 100 { return String(format: "%.0f MB/s", mb) }
        return String(format: "%.1f MB/s", mb)
    }

    public static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "—" }
        let s = Int(seconds.rounded())
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(s % 60)s" }
        return "\(s / 3600)h \((s % 3600) / 60)m"
    }
}

/// Thread-safe cancellation flag shared between the UI and a running test.
public final class CancelToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private let extraCheck: (() -> Bool)?

    public init(extraCheck: (() -> Bool)? = nil) { self.extraCheck = extraCheck }

    public func cancel() { lock.lock(); cancelled = true; lock.unlock() }

    public var isCancelled: Bool {
        lock.lock(); let c = cancelled; lock.unlock()
        if c { return true }
        if let extraCheck, extraCheck() { cancel(); return true }
        return false
    }
}

public struct DriveError: LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }

    static func posix(_ what: String, _ code: Int32 = errno) -> DriveError {
        DriveError("\(what): \(String(cString: strerror(code)))")
    }
}

/// Monotonic clock in seconds.
@inline(__always) public func monotonicSeconds() -> Double {
    Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
}

/// Page-aligned buffer, required for uncached (F_NOCACHE) and raw-device I/O.
final class AlignedBuffer {
    let pointer: UnsafeMutableRawPointer
    let size: Int
    init(size: Int, alignment: Int = 16384) {
        var p: UnsafeMutableRawPointer?
        precondition(posix_memalign(&p, alignment, size) == 0, "out of memory")
        pointer = p!
        self.size = size
        memset(pointer, 0, size)
    }
    deinit { free(pointer) }
}
