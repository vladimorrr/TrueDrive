// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import CDriveKit
import Foundation

public enum CapacityVerdict: String, Codable, Sendable {
    case genuine, fake, damaged, inconclusive
}

public struct CapacityResult: Codable, Sendable {
    public var advertisedBytes: Int64
    public var usedBeforeBytes: Int64
    public var testedBytes: Int64 = 0
    public var okBytes: Int64 = 0
    public var corruptBytes: Int64 = 0
    public var aliasedBytes: Int64 = 0
    public var unreadableBytes: Int64 = 0
    /// Position (in write order) of the first bad block, if any.
    public var firstBadOffset: Int64?
    public var okBytesAfterFirstBad: Int64 = 0
    public var writeBytesPerSecond: Double = 0
    public var readBytesPerSecond: Double = 0
    public var writeError: String?

    public init(advertisedBytes: Int64, usedBeforeBytes: Int64) {
        self.advertisedBytes = advertisedBytes
        self.usedBeforeBytes = usedBeforeBytes
    }

    public var badBytes: Int64 { corruptBytes + aliasedBytes + unreadableBytes }

    /// Usable capacity: data that was already there plus what verified correctly.
    public var estimatedRealBytes: Int64 { usedBeforeBytes + okBytes }

    public var verdict: CapacityVerdict {
        guard testedBytes > 0 else { return .inconclusive }
        if badBytes == 0 && writeError == nil { return .genuine }
        if badBytes == 0 { return .damaged }
        let badFraction = Double(badBytes) / Double(testedBytes)
        // Fake drives lose everything past their real size, so failures form one
        // contiguous tail (or show wrapped/aliased data). Scattered failures mean damage.
        let afterFirst = testedBytes - (firstBadOffset ?? 0)
        let tailIsContiguous = afterFirst > 0 && Double(okBytesAfterFirstBad) / Double(afterFirst) < 0.02
        if aliasedBytes > 0 || (badFraction > 0.05 && tailIsContiguous) { return .fake }
        return .damaged
    }
}

/// Fake-capacity ("fight flash fraud") test that works through the file system,
/// so it never touches existing files: it fills the *free* space with verifiable
/// data, reads every byte back, then deletes its own files.
public final class CapacityTester {
    public static let folderName = "TrueDrive-FakeCheck.noindex" // .noindex keeps Spotlight out
    static let manifestName = "manifest.json"
    static let manifestSize = 4096

    public enum Phase: String, Sendable { case writing, verifying }

    public struct Progress: Sendable {
        public var phase: Phase
        public var bytesDone: Int64
        public var bytesTotal: Int64
        public var bytesPerSecond: Double
        public var okBytes: Int64
        public var badBytes: Int64

        public init(phase: Phase, bytesDone: Int64, bytesTotal: Int64, bytesPerSecond: Double, okBytes: Int64, badBytes: Int64) {
            self.phase = phase; self.bytesDone = bytesDone; self.bytesTotal = bytesTotal
            self.bytesPerSecond = bytesPerSecond; self.okBytes = okBytes; self.badBytes = badBytes
        }

        public var fraction: Double { bytesTotal > 0 ? min(1, Double(bytesDone) / Double(bytesTotal)) : 0 }
        public var secondsRemaining: Double {
            bytesPerSecond > 0 ? Double(max(0, bytesTotal - bytesDone)) / bytesPerSecond : .infinity
        }
    }

    struct Manifest: Codable {
        var version = 1
        var seed: UInt64
        var fileSize: Int64
        var advertisedBytes: Int64
        var usedBeforeBytes: Int64
        var writtenBytes: Int64 = 0
        var writeBytesPerSecond: Double = 0
        var writeError: String?
        var finished = false
    }

    public let volumePath: String
    /// Developer option: stop writing after this many bytes (CLI `--limit`). nil = fill all free space.
    public var maxBytes: Int64?
    let fileSize: Int64
    let chunkSize: Int
    var directory: String { (volumePath as NSString).appendingPathComponent(Self.folderName) }
    var manifestPath: String { (directory as NSString).appendingPathComponent(Self.manifestName) }

    /// - Parameter fileSize: 1 GiB keeps every file under the FAT32 4 GiB limit.
    public init(volumePath: String, fileSize: Int64 = 1 << 30, chunkSize: Int = 16 << 20) {
        precondition(fileSize % Int64(TestPattern.blockSize) == 0 && chunkSize % TestPattern.blockSize == 0)
        self.volumePath = volumePath
        self.fileSize = fileSize
        self.chunkSize = chunkSize
    }

    // MARK: Public API

    public static func hasLeftovers(volumePath: String) -> Bool {
        FileManager.default.fileExists(atPath: (volumePath as NSString).appendingPathComponent(folderName))
    }

    public static func hasCompletedWrite(volumePath: String) -> Bool {
        let t = CapacityTester(volumePath: volumePath)
        return (try? t.readManifest())?.finished == true
    }

    /// Deletes only this app's own test folder.
    public static func removeTestFiles(volumePath: String) throws {
        let dir = (volumePath as NSString).appendingPathComponent(folderName)
        guard FileManager.default.fileExists(atPath: dir) else { return }
        try FileManager.default.removeItem(atPath: dir)
    }

    /// Fill, then verify. Test files are always removed afterwards unless `keepFiles`.
    public func run(token: CancelToken, keepFiles: Bool = false,
                    progress: @escaping (Progress) -> Void) throws -> CapacityResult {
        defer { if !keepFiles || token.isCancelled { try? Self.removeTestFiles(volumePath: volumePath) } }
        try write(token: token, progress: progress)
        return try verify(token: token, progress: progress)
    }

    // MARK: Write

    @discardableResult
    public func write(token: CancelToken, progress: @escaping (Progress) -> Void) throws -> Int64 {
        try? Self.removeTestFiles(volumePath: volumePath)
        guard let space = DiskEnumerator.spaceInfo(path: volumePath) else {
            throw DriveError("Can't read free space on \(volumePath)")
        }
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: false)

        var manifest = Manifest(seed: UInt64.random(in: 1...UInt64.max), fileSize: fileSize,
                                advertisedBytes: space.total, usedBeforeBytes: space.total - space.free)
        try writeManifest(manifest, create: true)
        let budget = DiskEnumerator.spaceInfo(path: volumePath)?.free ?? space.free

        let buf = AlignedBuffer(size: chunkSize)
        let blocksPerFile = fileSize / Int64(TestPattern.blockSize)
        var written: Int64 = 0
        var fileNo = 0
        var diskFull = false
        let throttle = Throttle()
        let speed = SpeedMeter()
        let start = monotonicSeconds()

        while !diskFull {
            if token.isCancelled { throw CancellationError() }
            if let maxBytes, written >= maxBytes { break }
            let path = filePath(fileNo)
            let fd = open(path, O_CREAT | O_WRONLY | O_TRUNC, 0o644)
            if fd < 0 {
                if errno == ENOSPC { break }
                throw DriveError.posix("Couldn't create test file")
            }
            _ = dh_set_nocache(fd, 1)
            var fileBytes: Int64 = 0
            var block = UInt64(Int64(fileNo) * blocksPerFile)

            while fileBytes < fileSize {
                if token.isCancelled { close(fd); throw CancellationError() }
                if let maxBytes, written >= maxBytes { break }
                let len = Int(min(Int64(chunkSize), fileSize - fileBytes))
                TestPattern.fillParallel(buf.pointer, blockCount: len / TestPattern.blockSize, firstIndex: block, seed: manifest.seed)
                let t0 = monotonicSeconds()
                let n = Foundation.write(fd, buf.pointer, len)
                if n < 0 {
                    let e = errno
                    if e == EINTR { continue }
                    if e != ENOSPC && e != EFBIG { manifest.writeError = "Write error after \(ByteFormat.string(written)): \(String(cString: strerror(e)))" }
                    diskFull = true
                    break
                }
                let full = n / TestPattern.blockSize * TestPattern.blockSize
                fileBytes += Int64(full)
                written += Int64(full)
                block += UInt64(full / TestPattern.blockSize)
                speed.add(bytes: n, seconds: monotonicSeconds() - t0)
                if n < len {
                    if full != n { _ = ftruncate(fd, off_t(fileBytes)) }
                    diskFull = true
                    break
                }
                if throttle.ready() {
                    progress(Progress(phase: .writing, bytesDone: written, bytesTotal: max(min(budget, maxBytes ?? budget), written),
                                      bytesPerSecond: speed.rate, okBytes: 0, badBytes: 0))
                }
            }
            if dh_full_fsync(fd) != 0, manifest.writeError == nil, errno == EIO {
                manifest.writeError = "The drive reported an I/O error while flushing data."
            }
            close(fd)
            if fileBytes == 0 { unlink(path) }
            fileNo += 1
        }

        let elapsed = monotonicSeconds() - start
        manifest.writtenBytes = written
        manifest.writeBytesPerSecond = elapsed > 0 ? Double(written) / elapsed : 0
        manifest.finished = true
        try writeManifest(manifest, create: false)
        progress(Progress(phase: .writing, bytesDone: written, bytesTotal: written,
                          bytesPerSecond: manifest.writeBytesPerSecond, okBytes: 0, badBytes: 0))
        return written
    }

    // MARK: Verify

    public func verify(token: CancelToken, progress: @escaping (Progress) -> Void) throws -> CapacityResult {
        let manifest = try readManifest()
        let files = try testFiles()
        let blocksPerFile = manifest.fileSize / Int64(TestPattern.blockSize)
        let total = files.reduce(Int64(0)) { $0 + $1.size }

        var r = CapacityResult(advertisedBytes: manifest.advertisedBytes, usedBeforeBytes: manifest.usedBeforeBytes)
        r.testedBytes = total
        r.writeBytesPerSecond = manifest.writeBytesPerSecond
        r.writeError = manifest.writeError

        let buf = AlignedBuffer(size: chunkSize)
        let states = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize / TestPattern.blockSize)
        defer { states.deallocate() }
        let throttle = Throttle()
        let speed = SpeedMeter()
        var done: Int64 = 0
        let start = monotonicSeconds()
        let bs = Int64(TestPattern.blockSize)

        func markBad(at globalOffset: Int64) {
            if r.firstBadOffset == nil || globalOffset < r.firstBadOffset! { r.firstBadOffset = globalOffset }
        }

        for f in files {
            let fd = open(f.path, O_RDONLY)
            guard fd >= 0 else { throw DriveError.posix("Couldn't open test file") }
            defer { close(fd) }
            _ = dh_set_nocache(fd, 1)
            let firstBlock = Int64(f.number) * blocksPerFile
            var off: Int64 = 0
            while off < f.size {
                if token.isCancelled { throw CancellationError() }
                let len = Int(min(Int64(chunkSize), f.size - off))
                let t0 = monotonicSeconds()
                let n = pread(fd, buf.pointer, len, off_t(off))
                let blockBase = firstBlock + off / bs
                if n < 0 && errno == EINTR { continue }
                if n <= 0 {
                    // Unreadable region (I/O error) or premature end of file.
                    r.unreadableBytes += Int64(len)
                    markBad(at: blockBase * bs)
                    off += Int64(len); done += Int64(len)
                    continue
                }
                speed.add(bytes: n, seconds: monotonicSeconds() - t0)
                let blocks = n / TestPattern.blockSize
                TestPattern.checkParallel(buf.pointer, blockCount: blocks, firstIndex: UInt64(blockBase), seed: manifest.seed, states: states)
                for b in 0..<blocks {
                    let idx = blockBase + Int64(b)
                    switch states[b] {
                    case 0:
                        r.okBytes += bs
                        if let first = r.firstBadOffset, idx * bs > first { r.okBytesAfterFirstBad += bs }
                    case 1: r.aliasedBytes += bs; markBad(at: idx * bs)
                    default: r.corruptBytes += bs; markBad(at: idx * bs)
                    }
                }
                off += Int64(n); done += Int64(n)
                if throttle.ready() {
                    progress(Progress(phase: .verifying, bytesDone: done, bytesTotal: total, bytesPerSecond: speed.rate,
                                      okBytes: r.okBytes, badBytes: r.badBytes))
                }
            }
        }
        let elapsed = monotonicSeconds() - start
        r.readBytesPerSecond = elapsed > 0 ? Double(done) / elapsed : 0
        progress(Progress(phase: .verifying, bytesDone: total, bytesTotal: total, bytesPerSecond: r.readBytesPerSecond,
                          okBytes: r.okBytes, badBytes: r.badBytes))
        return r
    }

    // MARK: Files

    func filePath(_ n: Int) -> String {
        (directory as NSString).appendingPathComponent(String(format: "%06d.dht", n))
    }

    struct TestFile { let number: Int; let path: String; let size: Int64 }

    func testFiles() throws -> [TestFile] {
        let names = try FileManager.default.contentsOfDirectory(atPath: directory)
        return names.compactMap { name -> TestFile? in
            guard name.hasSuffix(".dht"), let n = Int(name.dropLast(4)) else { return nil }
            let path = (directory as NSString).appendingPathComponent(name)
            var st = stat()
            guard stat(path, &st) == 0 else { return nil }
            return TestFile(number: n, path: path, size: Int64(st.st_size) / Int64(TestPattern.blockSize) * Int64(TestPattern.blockSize))
        }.sorted { $0.number < $1.number }
    }

    /// The manifest is pre-sized so it can be rewritten in place on a full disk.
    func writeManifest(_ m: Manifest, create: Bool) throws {
        var data = try JSONEncoder().encode(m)
        guard data.count < Self.manifestSize else { throw DriveError("Manifest too large") }
        data.append(Data(repeating: 0x20, count: Self.manifestSize - data.count))
        let fd = open(manifestPath, create ? (O_CREAT | O_WRONLY | O_TRUNC) : O_WRONLY, 0o644)
        guard fd >= 0 else { throw DriveError.posix("Couldn't write manifest") }
        defer { close(fd) }
        let n = data.withUnsafeBytes { pwrite(fd, $0.baseAddress, $0.count, 0) }
        guard n == data.count else { throw DriveError.posix("Couldn't write manifest") }
        _ = dh_full_fsync(fd)
    }

    func readManifest() throws -> Manifest {
        guard let data = FileManager.default.contents(atPath: manifestPath) else {
            throw DriveError("No test data found on this volume.")
        }
        return try JSONDecoder().decode(Manifest.self, from: data)
    }
}

/// Emits at most ~8 updates per second.
final class Throttle {
    private var last = 0.0
    private let interval: Double
    init(interval: Double = 0.125) { self.interval = interval }
    func ready() -> Bool {
        let now = monotonicSeconds()
        if now - last >= interval { last = now; return true }
        return false
    }
}

/// Smoothed throughput (exponential moving average over ~1 s of I/O).
final class SpeedMeter {
    private var bytes = 0.0, seconds = 0.0
    private(set) var rate = 0.0
    func add(bytes b: Int, seconds s: Double) {
        bytes += Double(b); seconds += s
        if seconds >= 0.25 {
            let inst = bytes / seconds
            rate = rate == 0 ? inst : rate * 0.7 + inst * 0.3
            bytes = 0; seconds = 0
        }
    }
}

public enum VolumeInspector {
    /// Items file systems and macOS create on their own; not user data.
    static let systemNames: Set<String> = [
        ".Spotlight-V100", ".fseventsd", ".Trashes", ".TemporaryItems", ".DS_Store", ".DocumentRevisions-V100",
        ".VolumeIcon.icns", ".metadata_never_index", ".com.apple.timemachine.donotpresent", "System Volume Information",
        "$RECYCLE.BIN", ".apdisk", ".HFS+ Private Directory Data\r", ".journal", ".journal_info_block",
        CapacityTester.folderName, Benchmark.fileName,
    ]

    /// Everything the UI needs to know about a volume's contents, gathered in one
    /// pass so it can run off the main thread.
    public struct Summary: Sendable {
        public let userItems: [String]
        public let hasLeftovers: Bool
        public let leftoversComplete: Bool
    }

    public static func summary(at path: String) -> Summary {
        Summary(userItems: userItems(at: path),
                hasLeftovers: CapacityTester.hasLeftovers(volumePath: path),
                leftoversComplete: CapacityTester.hasCompletedWrite(volumePath: path))
    }

    /// Top-level names of files the user stored on the volume (system clutter excluded).
    public static func userItems(at path: String, limit: Int = 5) -> [String] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return [] }
        return Array(names.filter { !systemNames.contains($0) && !$0.hasPrefix("._") }.sorted().prefix(limit))
    }
}
