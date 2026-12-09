// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import DriveCore
import Foundation

// truedrive-cli — command-line companion. `list` and `health` are read-only.
// Write tests refuse the macOS drive outright and other protected drives
// unless --allow-protected is given.

setvbuf(stdout, nil, _IONBF, 0)
var args = Array(CommandLine.arguments.dropFirst())
let json = args.contains("--json")
let allowProtected = args.contains("--allow-protected")
/// Developer option for quick end-to-end tests: `--limit 2G`
var limitBytes: Int64?
if let i = args.firstIndex(of: "--limit"), i + 1 < args.count {
    let v = args[i + 1].uppercased()
    let mult: Int64 = v.hasSuffix("G") ? 1 << 30 : v.hasSuffix("M") ? 1 << 20 : 1
    limitBytes = Int64(v.trimmingCharacters(in: CharacterSet(charactersIn: "GM"))).map { $0 * mult }
    args.remove(at: i + 1)
}
args.removeAll { $0.hasPrefix("--") }

func fail(_ msg: String) -> Never { FileHandle.standardError.write(Data("error: \(msg)\n".utf8)); exit(1) }
func printJSON<T: Encodable>(_ v: T) {
    let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(decoding: try! e.encode(v), as: UTF8.self))
}

let usage = """
usage: truedrive-cli <command> [args] [--json]
  list                     List drives and volumes
  health <diskN>           Health / SMART report (read-only)
  fakecheck <mountpoint>   Fake-capacity test on a volume's free space
  bench <mountpoint>       Speed test with a temporary file
  scan <diskN>             Read-only surface scan (needs sudo for real drives)
"""

func drive(forVolume path: String) -> DriveInfo {
    let drives = DiskEnumerator.listDrives(includeDiskImages: true)
    guard let d = drives.first(where: { $0.volumes.contains { $0.mountPath == path } }) else { fail("no mounted volume at \(path)") }
    if d.containsBootVolume { fail("refusing to write to the drive that holds macOS") }
    if let reason = d.writeBlock(policy: SafetyPolicy()), !allowProtected { fail("\(reason) Pass --allow-protected to override.") }
    return d
}

let token = CancelToken()
signal(SIGINT, SIG_IGN)
let sigSrc = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
sigSrc.setEventHandler { token.cancel(); print("\nstopping…") }
sigSrc.resume()

switch args.first {
case "list":
    let drives = DiskEnumerator.listDrives(includeDiskImages: true)
    if json { printJSON(drives); break }
    for d in drives {
        let smart = d.isNVMeSMARTCapable ? "NVMe SMART" : d.isATASMARTCapable ? "ATA SMART" : "no SMART"
        print("\(d.bsdName)\t\(ByteFormat.string(d.sizeBytes))\t\(d.bus.label)\t\(d.isInternal ? "internal" : "external")\t\(smart)\t\(d.displayName)\(d.containsBootVolume ? "  [macOS]" : "")")
        for v in d.volumes { print("    \(v.mountPath)  \(v.fileSystem)  \(ByteFormat.string(v.freeBytes)) free of \(ByteFormat.string(v.totalBytes))") }
    }

case "health":
    guard args.count > 1 else { fail(usage) }
    guard let d = DiskEnumerator.listDrives(includeDiskImages: true).first(where: { $0.bsdName == args[1] }) else { fail("no such disk \(args[1])") }
    let r = HealthEngine.report(for: d)
    if json { printJSON(r); break }
    print("\(d.displayName)  —  \(r.status.rawValue)\(r.score.map { "  \($0)%" } ?? "")   (source: \(r.source.rawValue))")
    if let t = r.temperatureC { print("Temperature: \(t) °C") }
    for f in r.factors { print("  [\(f.severity.rawValue)] \(f.title)") }
    for row in r.rows { print("  \(row.label): \(row.value)") }
    for a in r.attributes { print(String(format: "  %3d %-34@ %3d %3d %3d  %@", a.id, a.name, a.value, a.worst, a.threshold, a.rawString)) }
    if let n = r.note { print(n) }

case "fakecheck":
    guard args.count > 1 else { fail(usage) }
    _ = drive(forVolume: args[1])
    do {
        let tester = CapacityTester(volumePath: args[1])
        tester.maxBytes = limitBytes
        let r = try tester.run(token: token) { p in
            print(String(format: "\r%@ %5.1f%%  %@  %@ left   ", p.phase.rawValue, p.fraction * 100,
                         ByteFormat.speed(p.bytesPerSecond), ByteFormat.duration(p.secondsRemaining)), terminator: "")
        }
        print()
        if json { printJSON(r) } else {
            print("Verdict: \(r.verdict.rawValue.uppercased())")
            print("Tested \(ByteFormat.string(r.testedBytes)), OK \(ByteFormat.string(r.okBytes)), bad \(ByteFormat.string(r.badBytes)) (aliased \(ByteFormat.string(r.aliasedBytes)))")
            print("Write \(ByteFormat.speed(r.writeBytesPerSecond)), read \(ByteFormat.speed(r.readBytesPerSecond))")
        }
    } catch is CancellationError {
        print("\nStopped. Test files were removed.")
    } catch { fail(error.localizedDescription) }

case "bench":
    guard args.count > 1 else { fail(usage) }
    _ = drive(forVolume: args[1])
    do {
        try Benchmark(volumePath: args[1], fileSize: 256 << 20, randomSeconds: 2).run(token: token, onProgress: { _, _, _ in }) { r in
            print("\(r.kind.title.padding(toLength: 18, withPad: " ", startingAt: 0)) \(ByteFormat.speed(r.bytesPerSecond))\(r.iops.map { String(format: "  (%.0f IOPS)", $0) } ?? "")")
        }
    } catch is CancellationError {
        print("Stopped.")
    } catch { fail(error.localizedDescription) }

case "scan":
    guard args.count > 1 else { fail(usage) }
    let s = SurfaceScanner(bsdName: args[1], cellCount: 64).run(token: token) { s in
        print(String(format: "\r%5.1f%%  %@   ", s.fraction * 100, ByteFormat.speed(s.bytesPerSecond)), terminator: "")
    }
    print()
    if let e = s.error { fail(e) }
    if json { printJSON(s) } else {
        print("Scanned \(ByteFormat.string(s.doneBytes)): \(s.badSectorCount) unreadable sectors, \(s.slowCount) slow, \(s.verySlowCount) very slow")
    }

default:
    print(usage)
}
