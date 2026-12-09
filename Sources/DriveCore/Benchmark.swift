// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import CDriveKit
import Foundation

public enum BenchKind: String, CaseIterable, Codable, Sendable {
    case seqRead, seqWrite, rndRead, rndWrite

    public var title: String {
        switch self {
        case .seqRead: return "Sequential Read"
        case .seqWrite: return "Sequential Write"
        case .rndRead: return "4K Random Read"
        case .rndWrite: return "4K Random Write"
        }
    }
    public var short: String {
        switch self {
        case .seqRead: return "SEQ Read"
        case .seqWrite: return "SEQ Write"
        case .rndRead: return "4K Read"
        case .rndWrite: return "4K Write"
        }
    }
}

public struct BenchResult: Codable, Hashable, Sendable {
    public let kind: BenchKind
    public let bytesPerSecond: Double
    public let iops: Double?
    /// True when the test was stopped early (value = best speed reached).
    public var partial = false

    public init(kind: BenchKind, bytesPerSecond: Double, iops: Double?, partial: Bool = false) {
        self.kind = kind; self.bytesPerSecond = bytesPerSecond; self.iops = iops; self.partial = partial
    }
}

/// CrystalDiskMark-style benchmark on a temporary file (deleted afterwards).
/// Uncached I/O (F_NOCACHE) so results reflect the drive, not RAM.
public final class Benchmark {
    public static let fileName = ".TrueDrive-benchmark.tmp"
    public let volumePath: String
    public let fileSize: Int64
    let seqBlock = 8 << 20
    let rndBlock = 4096
    let rndSeconds: Double

    public init(volumePath: String, fileSize: Int64 = 1 << 30, randomSeconds: Double = 4) {
        self.volumePath = volumePath
        self.fileSize = fileSize / (8 << 20) * (8 << 20)
        self.rndSeconds = randomSeconds
    }

    var path: String { (volumePath as NSString).appendingPathComponent(Self.fileName) }

    /// `onProgress(kind, fractionOfThisTest, currentBytesPerSecond)`
    public func run(token: CancelToken,
                    onProgress: @escaping (BenchKind, Double, Double) -> Void,
                    onResult: @escaping (BenchResult) -> Void) throws {
        guard let space = DiskEnumerator.spaceInfo(path: volumePath) else { throw DriveError("Can't read free space") }
        guard space.free > fileSize + (64 << 20) else {
            throw DriveError("Not enough free space: the test needs \(ByteFormat.string(fileSize + (64 << 20))).")
        }
        defer { unlink(path) }

        let pool = AlignedBuffer(size: seqBlock)
        TestPattern.fill(pool.pointer, blockCount: seqBlock / TestPattern.blockSize, firstIndex: 0,
                         seed: UInt64.random(in: 1...UInt64.max))

        onResult(try sequentialWrite(pool, token, onProgress))
        onResult(try sequentialRead(pool, token, onProgress))
        onResult(try random(write: true, pool, token, onProgress))
        onResult(try random(write: false, pool, token, onProgress))
    }

    func sequentialWrite(_ buf: AlignedBuffer, _ token: CancelToken, _ p: (BenchKind, Double, Double) -> Void) throws -> BenchResult {
        let fd = open(path, O_CREAT | O_WRONLY | O_TRUNC, 0o600)
        guard fd >= 0 else { throw DriveError.posix("Couldn't create benchmark file") }
        defer { close(fd) }
        _ = dh_set_nocache(fd, 1)
        let meter = SpeedMeter(), throttle = Throttle()
        var done: Int64 = 0
        let start = monotonicSeconds()
        while done < fileSize {
            if token.isCancelled { throw CancellationError() }
            // Vary the first word so no two blocks are identical (defeats dedup/compression).
            buf.pointer.storeBytes(of: UInt64(done), as: UInt64.self)
            let t0 = monotonicSeconds()
            let n = Foundation.write(fd, buf.pointer, seqBlock)
            guard n == seqBlock else { throw DriveError.posix("Write failed") }
            meter.add(bytes: n, seconds: monotonicSeconds() - t0)
            done += Int64(n)
            if throttle.ready() { p(.seqWrite, Double(done) / Double(fileSize), meter.rate) }
        }
        _ = dh_full_fsync(fd)
        let bps = Double(fileSize) / (monotonicSeconds() - start)
        p(.seqWrite, 1, bps)
        return BenchResult(kind: .seqWrite, bytesPerSecond: bps, iops: nil)
    }

    func sequentialRead(_ buf: AlignedBuffer, _ token: CancelToken, _ p: (BenchKind, Double, Double) -> Void) throws -> BenchResult {
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { throw DriveError.posix("Couldn't open benchmark file") }
        defer { close(fd) }
        _ = dh_set_nocache(fd, 1)
        let meter = SpeedMeter(), throttle = Throttle()
        var done: Int64 = 0
        let start = monotonicSeconds()
        while done < fileSize {
            if token.isCancelled { throw CancellationError() }
            let t0 = monotonicSeconds()
            let n = pread(fd, buf.pointer, seqBlock, off_t(done))
            guard n > 0 else { throw DriveError.posix("Read failed") }
            meter.add(bytes: n, seconds: monotonicSeconds() - t0)
            done += Int64(n)
            if throttle.ready() { p(.seqRead, Double(done) / Double(fileSize), meter.rate) }
        }
        let bps = Double(fileSize) / (monotonicSeconds() - start)
        p(.seqRead, 1, bps)
        return BenchResult(kind: .seqRead, bytesPerSecond: bps, iops: nil)
    }

    func random(write: Bool, _ buf: AlignedBuffer, _ token: CancelToken, _ p: (BenchKind, Double, Double) -> Void) throws -> BenchResult {
        let kind: BenchKind = write ? .rndWrite : .rndRead
        let fd = open(path, write ? O_WRONLY : O_RDONLY)
        guard fd >= 0 else { throw DriveError.posix("Couldn't open benchmark file") }
        defer { close(fd) }
        _ = dh_set_nocache(fd, 1)
        let blocks = UInt64(fileSize) / UInt64(rndBlock)
        var x = UInt64.random(in: 1...UInt64.max)
        var ops = 0
        let throttle = Throttle()
        let start = monotonicSeconds()
        var elapsed = 0.0
        while elapsed < rndSeconds {
            if token.isCancelled { throw CancellationError() }
            x ^= x << 13; x ^= x >> 7; x ^= x << 17
            let off = off_t((x % blocks) * UInt64(rndBlock))
            let n = write ? pwrite(fd, buf.pointer + (ops % 2048) * rndBlock, rndBlock, off)
                          : pread(fd, buf.pointer, rndBlock, off)
            guard n == rndBlock else { throw DriveError.posix(write ? "Write failed" : "Read failed") }
            ops += 1
            elapsed = monotonicSeconds() - start
            if throttle.ready() { p(kind, min(1, elapsed / rndSeconds), Double(ops * rndBlock) / elapsed) }
        }
        if write { _ = dh_full_fsync(fd) }
        let total = monotonicSeconds() - start
        let iops = Double(ops) / total
        p(kind, 1, iops * Double(rndBlock))
        return BenchResult(kind: kind, bytesPerSecond: iops * Double(rndBlock), iops: iops)
    }
}

/// Read-only speed test for protected drives (e.g. the macOS drive): reads
/// existing large files with the cache bypassed. Never writes, needs no password.
public final class ReadOnlyBenchmark {
    public let volumePath: String
    let budget: Int64
    let rndSeconds: Double
    let block = 8 << 20

    public init(volumePath: String, budget: Int64 = 1 << 30, randomSeconds: Double = 4) {
        self.volumePath = volumePath
        self.budget = budget
        self.rndSeconds = randomSeconds
    }

    struct Source { let path: String; let size: Int64 }

    /// Largest readable files on the volume, up to the budget.
    func sources() -> [Source] {
        let roots: [String] = volumePath == "/"
            ? ["/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld", "/System/Library/dyld",
               "/System/Library/Frameworks", "/System/Library/PrivateFrameworks", "/Applications", "/Library"]
            : [volumePath]
        var found: [Source] = []
        var seen = 0
        let fm = FileManager.default
        for root in roots where fm.fileExists(atPath: root) {
            guard let e = fm.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                                        options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in e {
                seen += 1
                if seen > 40_000 { break }
                guard let v = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true,
                      let size = v.fileSize, size >= 16 << 20, access(url.path, R_OK) == 0 else { continue }
                found.append(Source(path: url.path, size: Int64(size)))
            }
        }
        var picked: [Source] = []
        var total: Int64 = 0
        for s in found.sorted(by: { $0.size > $1.size }) where total < budget {
            picked.append(s); total += s.size
        }
        return picked
    }

    public func run(token: CancelToken, onProgress: @escaping (BenchKind, Double, Double) -> Void,
                    onResult: @escaping (BenchResult) -> Void) throws {
        let files = sources()
        let total = min(budget, files.reduce(0) { $0 + $1.size })
        guard total >= 128 << 20 else { throw DriveError("Not enough existing data on this drive to measure read speed without writing.") }
        let buf = AlignedBuffer(size: block)

        // Sequential read
        var done: Int64 = 0
        let meter = SpeedMeter(), throttle = Throttle()
        let start = monotonicSeconds()
        outer: for f in files {
            let fd = open(f.path, O_RDONLY)
            guard fd >= 0 else { continue }
            defer { close(fd) }
            _ = dh_set_nocache(fd, 1)
            var off: Int64 = 0
            while off < f.size && done < total {
                if token.isCancelled { throw CancellationError() }
                let len = Int(min(Int64(block), f.size - off))
                let t0 = monotonicSeconds()
                let n = pread(fd, buf.pointer, len, off_t(off))
                if n <= 0 { break }
                meter.add(bytes: n, seconds: monotonicSeconds() - t0)
                off += Int64(n); done += Int64(n)
                if throttle.ready() { onProgress(.seqRead, Double(done) / Double(total), meter.rate) }
                if done >= total { break outer }
            }
        }
        let seq = Double(done) / (monotonicSeconds() - start)
        onProgress(.seqRead, 1, seq)
        onResult(BenchResult(kind: .seqRead, bytesPerSecond: seq, iops: nil))

        // 4K random read across the same files
        let fds = files.compactMap { f -> (Int32, Int64)? in
            let fd = open(f.path, O_RDONLY)
            guard fd >= 0 else { return nil }
            _ = dh_set_nocache(fd, 1)
            return (fd, f.size)
        }
        defer { fds.forEach { close($0.0) } }
        guard !fds.isEmpty else { return }
        var x = UInt64.random(in: 1...UInt64.max)
        var ops = 0
        let t0 = monotonicSeconds()
        var elapsed = 0.0
        while elapsed < rndSeconds {
            if token.isCancelled { throw CancellationError() }
            x ^= x << 13; x ^= x >> 7; x ^= x << 17
            let (fd, size) = fds[Int(x % UInt64(fds.count))]
            let off = off_t((x >> 8) % UInt64(size / 4096) * 4096)
            guard pread(fd, buf.pointer, 4096, off) == 4096 else { continue }
            ops += 1
            elapsed = monotonicSeconds() - t0
            if throttle.ready() { onProgress(.rndRead, min(1, elapsed / rndSeconds), Double(ops * 4096) / elapsed) }
        }
        let iops = Double(ops) / (monotonicSeconds() - t0)
        onProgress(.rndRead, 1, iops * 4096)
        onResult(BenchResult(kind: .rndRead, bytesPerSecond: iops * 4096, iops: iops))
    }
}
