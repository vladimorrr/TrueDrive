// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import CDriveKit
import IOKit
import Foundation

/// Read-only access to a whole raw device (/dev/rdiskN).
///
/// Raw devices are root-only on macOS. Instead of running anything as root,
/// TrueDrive asks Apple's own `authopen` tool (the same mechanism Apple's disk
/// tools use) to open the device read-only after the standard password prompt,
/// and receives the open file descriptor. Nothing else gets elevated rights.
public enum RawDevice {
    public static func openReadOnly(bsd: String) throws -> Int32 {
        guard SurfaceScanner.isValidWholeDisk(bsd) else { throw DriveError("Invalid device name.") }
        let path = "/dev/r\(bsd)"
        let direct = open(path, O_RDONLY)
        if direct >= 0 { return direct }

        var sv: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &sv) == 0 else { throw DriveError.posix("socketpair") }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/libexec/authopen")
        p.arguments = ["-stdoutpipe", path]
        p.standardOutput = FileHandle(fileDescriptor: sv[1], closeOnDealloc: false)
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch {
            close(sv[0]); close(sv[1])
            throw DriveError("Couldn't start macOS's disk access tool (authopen).")
        }
        close(sv[1]) // so we see EOF if authopen exits without sending a descriptor
        let fd = dh_recv_fd(sv[0])
        close(sv[0])
        p.waitUntilExit()
        guard fd >= 0 else {
            throw DriveError(p.terminationStatus == 0
                ? "macOS didn't grant access to \(path)."
                : "Access to the drive wasn't granted (password cancelled or not an administrator).")
        }
        return fd
    }
}

/// Live I/O counters kept by macOS for every drive (no admin needed, read-only).
public struct IOCounters: Sendable {
    public let bytesRead: UInt64
    public let bytesWritten: UInt64
    public let readOps: UInt64
    public let writeOps: UInt64
}

public enum IOStatistics {
    public static func counters(bsd: String) -> IOCounters? {
        var cur = DiskEnumerator.media(forBSD: bsd)
        guard cur != 0 else { return nil }
        for _ in 0..<16 {
            if IOObjectConformsTo(cur, "IOBlockStorageDriver") != 0,
               let stats = DiskEnumerator.property(cur, "Statistics") as? [String: Any] {
                IOObjectRelease(cur)
                func n(_ k: String) -> UInt64 { (stats[k] as? NSNumber)?.uint64Value ?? 0 }
                return IOCounters(bytesRead: n("Bytes (Read)"), bytesWritten: n("Bytes (Write)"),
                                  readOps: n("Operations (Read)"), writeOps: n("Operations (Write)"))
            }
            var parent: io_registry_entry_t = 0
            let kr = IORegistryEntryGetParentEntry(cur, kIOServicePlane, &parent)
            IOObjectRelease(cur)
            guard kr == KERN_SUCCESS else { return nil }
            cur = parent
        }
        IOObjectRelease(cur)
        return nil
    }
}
