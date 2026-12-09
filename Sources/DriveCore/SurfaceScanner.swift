// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import CDriveKit
import Foundation

/// Snapshot of a running or finished surface scan. Codable so the privileged
/// helper process can hand it to the app through a small JSON file.
public struct ScanSnapshot: Codable, Sendable {
    public enum Cell: UInt8, Codable, Sendable { case pending = 0, ok, slow, verySlow, error }

    public var device: String
    public var totalBytes: Int64 = 0
    public var doneBytes: Int64 = 0
    public var sectorSize: Int = 512
    public var bytesPerSecond: Double = 0
    public var cells: [UInt8]
    public var badSectors: [UInt64] = []
    public var badSectorCount = 0
    public var slowCount = 0
    public var verySlowCount = 0
    public var finished = false
    public var cancelled = false
    public var error: String?

    public init(device: String, cellCount: Int) {
        self.device = device
        self.cells = Array(repeating: 0, count: cellCount)
    }

    public var fraction: Double { totalBytes > 0 ? Double(doneBytes) / Double(totalBytes) : 0 }
}

/// Read-only surface scan of a whole raw device: reads every sector once,
/// times every read, and pinpoints unreadable sectors. Never writes.
public final class SurfaceScanner {
    public let bsdName: String
    let cellCount: Int
    static let maxListedBadSectors = 1000

    public init(bsdName: String, cellCount: Int = 512) {
        self.bsdName = bsdName
        self.cellCount = cellCount
    }

    public static func isValidWholeDisk(_ bsd: String) -> Bool {
        bsd.range(of: #"^disk[0-9]+$"#, options: .regularExpression) != nil
    }

    /// Opens the device (asking macOS for permission if needed) and scans it.
    public func run(token: CancelToken, onSnapshot: @escaping (ScanSnapshot) -> Void) -> ScanSnapshot {
        do {
            let fd = try RawDevice.openReadOnly(bsd: bsdName)
            defer { close(fd) }
            return run(fd: fd, token: token, onSnapshot: onSnapshot)
        } catch {
            var snap = ScanSnapshot(device: bsdName, cellCount: cellCount)
            snap.error = error.localizedDescription
            snap.finished = true
            onSnapshot(snap)
            return snap
        }
    }

    /// Scans an already-open, read-only raw device descriptor.
    public func run(fd: Int32, token: CancelToken, onSnapshot: @escaping (ScanSnapshot) -> Void) -> ScanSnapshot {
        var snap = ScanSnapshot(device: bsdName, cellCount: cellCount)
        var bsize: UInt32 = 0, bcount: UInt64 = 0
        guard dh_disk_geometry(fd, &bsize, &bcount) == 0, bsize > 0, bcount > 0 else {
            snap.error = "Couldn't read the device size."; snap.finished = true; return snap
        }
        let sector = Int(bsize)
        let total = Int64(bcount) * Int64(bsize)
        snap.sectorSize = sector
        snap.totalBytes = total

        // Start with 1 MiB reads; switch to 8 MiB once the drive proves fast,
        // so SSDs are scanned at full speed while slow cards keep fine detail.
        var chunk = max(sector, (1 << 20) / sector * sector)
        let bigChunk = max(sector, (8 << 20) / sector * sector)
        let buf = AlignedBuffer(size: bigChunk)
        let throttle = Throttle(interval: 0.25)
        let meter = SpeedMeter()
        var recent: [Double] = []
        var warmBytes: Int64 = 0, warmTime = 0.0
        var off: Int64 = 0

        func mark(_ start: Int64, _ len: Int64, _ cell: ScanSnapshot.Cell) {
            let a = Int(Double(start) / Double(total) * Double(cellCount))
            let b = Int(Double(start + len - 1) / Double(total) * Double(cellCount))
            for i in max(0, a)...min(cellCount - 1, b) where snap.cells[i] < cell.rawValue {
                snap.cells[i] = cell.rawValue
            }
        }

        func recordBad(_ byteOffset: Int64) {
            snap.badSectorCount += 1
            if snap.badSectors.count < Self.maxListedBadSectors {
                snap.badSectors.append(UInt64(byteOffset / Int64(sector)))
            }
        }

        /// A read failed: narrow it down to 64 KiB pieces, then to single sectors.
        func locateBadSectors(_ start: Int64, _ len: Int) {
            let piece = max(sector, (64 << 10) / sector * sector)
            var p = 0
            while p < len && !token.isCancelled {
                let plen = min(piece, len - p)
                if pread(fd, buf.pointer, plen, off_t(start + Int64(p))) != plen {
                    var s = 0
                    while s < plen && !token.isCancelled {
                        if pread(fd, buf.pointer, sector, off_t(start + Int64(p + s))) != sector { recordBad(start + Int64(p + s)) }
                        s += sector
                    }
                }
                p += plen
            }
        }

        while off < total {
            if token.isCancelled { snap.cancelled = true; break }
            let len = Int(min(Int64(chunk), total - off))
            let t0 = monotonicSeconds()
            let n = pread(fd, buf.pointer, len, off_t(off))
            let dt = monotonicSeconds() - t0

            if n == len {
                meter.add(bytes: n, seconds: dt)
                if chunk != bigChunk {
                    warmBytes += Int64(n); warmTime += dt
                    if warmBytes >= 32 << 20 && Double(warmBytes) / warmTime > 250e6 { chunk = bigChunk; recent.removeAll() }
                }
                var cell = ScanSnapshot.Cell.ok
                if recent.count >= 16 {
                    let median = recent.sorted()[recent.count / 2]
                    if dt > max(12 * median, 0.25) { cell = .verySlow; snap.verySlowCount += 1 }
                    else if dt > max(4 * median, median + 0.05) { cell = .slow; snap.slowCount += 1 }
                }
                if cell == .ok { recent.append(dt); if recent.count > 128 { recent.removeFirst() } }
                mark(off, Int64(len), cell)
            } else {
                locateBadSectors(off, len)
                mark(off, Int64(len), .error)
            }
            off += Int64(len)
            snap.doneBytes = off
            snap.bytesPerSecond = meter.rate
            if throttle.ready() { onSnapshot(snap) }
        }
        snap.finished = true
        onSnapshot(snap)
        return snap
    }
}
