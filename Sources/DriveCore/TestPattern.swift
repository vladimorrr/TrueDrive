// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import Foundation

/// Deterministic, incompressible test data in 4 KiB blocks.
///
/// Every block carries its own position and the session seed in its first
/// 16 bytes, followed by 4080 bytes of pseudo-random data derived from both.
/// That lets the verifier tell apart three outcomes per block:
///   * ok       – exactly what was written
///   * aliased  – a valid block from a *different* position (the classic sign
///                of a fake drive whose controller wraps writes around)
///   * corrupt  – anything else (bit rot, zeros, 0xFF, garbage)
public enum TestPattern {
    public static let blockSize = 4096
    static let words = blockSize / 8
    public static let magic: UInt64 = 0x726F_6D69_6461_6C76 // build signature

    @inline(__always) static func splitmix(_ x: UInt64) -> UInt64 {
        var z = x &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    @inline(__always) static func fillBlock(_ p: UnsafeMutablePointer<UInt64>, index: UInt64, seed: UInt64) {
        p[0] = index
        p[1] = seed ^ magic
        var x = splitmix(seed ^ (index &* 0xD6E8_FEB8_6659_FD93)) | 1
        var i = 2
        while i < words {
            x ^= x << 13; x ^= x >> 7; x ^= x << 17
            p[i] = x
            i += 1
        }
    }

    /// Fills `blockCount` consecutive blocks starting at global block `firstIndex`.
    public static func fill(_ buffer: UnsafeMutableRawPointer, blockCount: Int, firstIndex: UInt64, seed: UInt64) {
        let p = buffer.assumingMemoryBound(to: UInt64.self)
        for b in 0..<blockCount {
            fillBlock(p + b * words, index: firstIndex + UInt64(b), seed: seed)
        }
    }

    /// Multi-core fill: generation runs at many GB/s so fast SSDs stay I/O-bound.
    public static func fillParallel(_ buffer: UnsafeMutableRawPointer, blockCount: Int, firstIndex: UInt64, seed: UInt64) {
        let slices = max(1, min(ProcessInfo.processInfo.activeProcessorCount, blockCount / 256))
        DispatchQueue.concurrentPerform(iterations: slices) { i in
            let a = blockCount * i / slices, b = blockCount * (i + 1) / slices
            fill(buffer + a * blockSize, blockCount: b - a, firstIndex: firstIndex + UInt64(a), seed: seed)
        }
    }

    /// Multi-core verification. Writes one state per block into `states`
    /// (0 = ok, 1 = aliased, 2 = corrupt).
    public static func checkParallel(_ buffer: UnsafeRawPointer, blockCount: Int, firstIndex: UInt64, seed: UInt64,
                                     states: UnsafeMutablePointer<UInt8>) {
        let slices = max(1, min(ProcessInfo.processInfo.activeProcessorCount, blockCount / 256))
        DispatchQueue.concurrentPerform(iterations: slices) { i in
            let a = blockCount * i / slices, b = blockCount * (i + 1) / slices
            let scratch = UnsafeMutableRawPointer.allocate(byteCount: blockSize, alignment: 64)
            defer { scratch.deallocate() }
            for blk in a..<b {
                switch check(buffer + blk * blockSize, expectedIndex: firstIndex + UInt64(blk), seed: seed, scratch: scratch) {
                case .ok: states[blk] = 0
                case .aliased: states[blk] = 1
                case .corrupt: states[blk] = 2
                }
            }
        }
    }

    public enum BlockState: Sendable { case ok, aliased, corrupt }

    /// `scratch` must hold one block.
    public static func check(_ block: UnsafeRawPointer, expectedIndex: UInt64, seed: UInt64,
                             scratch: UnsafeMutableRawPointer) -> BlockState {
        let p = block.assumingMemoryBound(to: UInt64.self)
        guard p[1] == seed ^ magic else { return .corrupt }
        guard p[0] == expectedIndex else { return .aliased }
        fillBlock(scratch.assumingMemoryBound(to: UInt64.self), index: expectedIndex, seed: seed)
        return memcmp(block, scratch, blockSize) == 0 ? .ok : .corrupt
    }
}
