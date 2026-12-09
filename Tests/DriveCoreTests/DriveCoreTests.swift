// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import Foundation
import Testing
@testable import DriveCore

@Suite struct PatternTests {
    @Test func roundTrip() {
        let buf = AlignedBuffer(size: 64 * 4096), scratch = AlignedBuffer(size: 4096)
        TestPattern.fill(buf.pointer, blockCount: 64, firstIndex: 1000, seed: 42)
        for b in 0..<64 {
            #expect(TestPattern.check(buf.pointer + b * 4096, expectedIndex: UInt64(1000 + b), seed: 42, scratch: scratch.pointer) == .ok)
        }
    }

    @Test func detectsAliasing() {
        let buf = AlignedBuffer(size: 4096), scratch = AlignedBuffer(size: 4096)
        TestPattern.fill(buf.pointer, blockCount: 1, firstIndex: 5, seed: 7)
        #expect(TestPattern.check(buf.pointer, expectedIndex: 9, seed: 7, scratch: scratch.pointer) == .aliased)
    }

    @Test func detectsCorruption() {
        let buf = AlignedBuffer(size: 4096), scratch = AlignedBuffer(size: 4096)
        TestPattern.fill(buf.pointer, blockCount: 1, firstIndex: 5, seed: 7)
        buf.pointer.storeBytes(of: 0xFF, toByteOffset: 3000, as: UInt8.self)
        #expect(TestPattern.check(buf.pointer, expectedIndex: 5, seed: 7, scratch: scratch.pointer) == .corrupt)
        memset(buf.pointer, 0, 4096)
        #expect(TestPattern.check(buf.pointer, expectedIndex: 5, seed: 7, scratch: scratch.pointer) == .corrupt)
        #expect(TestPattern.check(buf.pointer, expectedIndex: 5, seed: 8, scratch: scratch.pointer) == .corrupt)
    }

    @Test func blocksAreUnique() {
        let buf = AlignedBuffer(size: 2 * 4096)
        TestPattern.fill(buf.pointer, blockCount: 2, firstIndex: 0, seed: 1)
        #expect(memcmp(buf.pointer + 16, buf.pointer + 4096 + 16, 4080) != 0)
    }
}

@Suite struct VerdictTests {
    func result(tested: Int64, ok: Int64, aliased: Int64 = 0, corrupt: Int64 = 0, firstBad: Int64? = nil, okAfter: Int64 = 0) -> CapacityResult {
        var r = CapacityResult(advertisedBytes: tested, usedBeforeBytes: 0)
        r.testedBytes = tested; r.okBytes = ok; r.aliasedBytes = aliased; r.corruptBytes = corrupt
        r.firstBadOffset = firstBad; r.okBytesAfterFirstBad = okAfter
        return r
    }
    @Test func genuine() { #expect(result(tested: 100, ok: 100).verdict == .genuine) }
    @Test func fakeByAliasing() { #expect(result(tested: 100, ok: 20, aliased: 80, firstBad: 0, okAfter: 20).verdict == .fake) }
    @Test func fakeByTail() { #expect(result(tested: 1000, ok: 300, corrupt: 700, firstBad: 300).verdict == .fake) }
    @Test func damagedScattered() { #expect(result(tested: 1000, ok: 990, corrupt: 10, firstBad: 100, okAfter: 890).verdict == .damaged) }
    @Test func inconclusive() { #expect(result(tested: 0, ok: 0).verdict == .inconclusive) }
}

@Suite struct HealthTests {
    func log(_ bytes: (inout [UInt8]) -> Void) -> NVMeHealthLog {
        var b = [UInt8](repeating: 0, count: 512)
        b[1] = 0x34; b[2] = 0x01 // 308 K = 35 °C
        b[3] = 100; b[4] = 10
        bytes(&b)
        return NVMeHealthLog(bytes: b)
    }

    @Test func parsesLog() {
        let l = log { b in b[5] = 3; b[48] = 0x10; b[128] = 0x27; b[129] = 0x02 }
        #expect(l.temperatureC == 35)
        #expect(l.percentUsed == 3)
        #expect(l.bytesWritten == 16 * 512_000)
        #expect(l.powerOnHours == 551)
    }

    @Test func healthyDrive() {
        let (score, status, _) = HealthScoring.evaluate(nvme: log { $0[5] = 1 })
        #expect(score == 99)
        #expect(status == .good)
    }

    @Test func mediaErrorsCaution() {
        let (score, status, _) = HealthScoring.evaluate(nvme: log { $0[160] = 3 })
        #expect(score == 90)
        #expect(status == .caution)
    }

    @Test func criticalIsBad() {
        let (score, status, _) = HealthScoring.evaluate(nvme: log { $0[0] = 0x04 })
        #expect(score <= 5)
        #expect(status == .bad)
        let (_, s2, _) = HealthScoring.evaluate(nvme: log { $0[3] = 5 }) // spare below threshold
        #expect(s2 == .bad)
    }

    @Test func ataParsing() {
        var data = [UInt8](repeating: 0, count: 512), th = [UInt8](repeating: 0, count: 512)
        // slot 0: id 5 reallocated, value 100, raw 8
        data[2] = 5; data[5] = 100; data[6] = 100; data[7] = 8
        // slot 1: id 194 temperature raw 41
        data[14] = 194; data[17] = 59; data[18] = 40; data[19] = 41
        th[2] = 5; th[3] = 10
        let attrs = ATASMARTParser.attributes(data: data, thresholds: th)
        #expect(attrs.count == 2)
        #expect(attrs[0].raw == 8 && attrs[0].threshold == 10)
        #expect(ATASMARTParser.temperature(attrs) == 41)
        let (score, status, _) = HealthScoring.evaluate(ata: attrs, passed: true)
        #expect(status == .caution)
        #expect(score == 91)
    }

    @Test func ataFailedThreshold() {
        let a = ATAAttribute(id: 5, name: "x", value: 5, worst: 5, threshold: 10, raw: 0, rawString: "0")
        #expect(HealthScoring.evaluate(ata: [a], passed: true).1 == .bad)
    }
}

@Suite struct DriveTests {
    func drive(_ vendor: String, _ model: String, bus: DriveBus = .usb, size: Int64 = 64_000_000_000, removable: Bool = true) -> DriveInfo {
        DriveInfo(bsdName: "disk9", model: model, vendor: vendor, revision: "", serial: "X", sizeBytes: size, blockSize: 512,
                  bus: bus, isInternal: false, isRemovableMedia: removable, isEjectable: true, isVirtual: false, isSolidState: nil,
                  isNVMeSMARTCapable: false, volumes: [], containsBootVolume: false)
    }

    @Test func cardReaderDetection() {
        #expect(drive("Generic", "SD/MMC").isCardMedia)
        #expect(drive("Apple", "SDXC Reader").isCardMedia)
        #expect(drive("Lexar", "Multi-Card Reader").isCardMedia)
        #expect(drive("", "", bus: .sdCard).isCardMedia)
        #expect(!drive("SanDisk", "Ultra").isCardMedia)
        #expect(!drive("Samsung", "Portable SSD T7", removable: false).isCardMedia)
    }

    @Test func formatDefaults() {
        let card32 = drive("Generic", "SD/MMC", size: 31_900_000_000)
        #expect(DiskFormatter.recommendedFileSystem(forBytes: card32.sizeBytes) == .fat32)
        #expect(DiskFormatter.recommendedFileSystem(forBytes: 128_000_000_000) == .exfat)
        #expect(DiskFormatter.recommendedScheme(for: .exfat, drive: card32) == .mbr)
        let ssd = drive("SanDisk", "Extreme 55AE", size: 1_000_000_000_000, removable: false)
        #expect(DiskFormatter.recommendedScheme(for: .exfat, drive: ssd) == .gpt)
        #expect(DiskFormatter.recommendedScheme(for: .apfs, drive: card32) == .gpt)
        #expect(DiskFormatter.sanitizeName("my card!", for: .fat32) == "MYCARD" || DiskFormatter.sanitizeName("my card!", for: .fat32) == "MY CARD")
        #expect(DiskFormatter.sanitizeName("", for: .exfat) == "Untitled")
    }

    @Test func safetyPolicy() {
        var boot = drive("Apple", "SSD", bus: .appleFabric, removable: false)
        boot.containsBootVolume = true
        #expect(boot.writeBlock(policy: SafetyPolicy(protectInternal: false, protectSystems: false)) != nil)
        var win = drive("SanDisk", "Ultra")
        win.systemContents = [.windows]
        #expect(win.writeBlock(policy: SafetyPolicy()) != nil)
        #expect(win.writeBlock(policy: SafetyPolicy(protectInternal: true, protectSystems: false)) == nil)
        var ro = drive("SanDisk", "Ultra")
        ro.isMediaWritable = false
        #expect(ro.writeBlock(policy: SafetyPolicy(protectInternal: false, protectSystems: false)) != nil)
    }

    @Test func fixSizeHasMargin() {
        var r = CapacityResult(advertisedBytes: 64_000_000_000, usedBeforeBytes: 0)
        r.testedBytes = 64_000_000_000; r.okBytes = 16_000_000_000; r.corruptBytes = 48_000_000_000; r.firstBadOffset = 16_000_000_000
        #expect(r.verdict == .fake)
        #expect(r.safeFixBytes < 16_000_000_000 && r.safeFixBytes > 14_500_000_000)
        #expect(r.safeFixBytes % (1 << 20) == 0)
    }
}
