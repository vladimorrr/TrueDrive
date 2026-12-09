// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import CDriveKit
import DiskArbitration
import Foundation
import IOKit

/// Lists physical drives and their mounted volumes using IOKit and DiskArbitration.
/// Read-only: nothing here touches drive contents.
public enum DiskEnumerator {

    public static func listDrives(includeDiskImages: Bool = false) -> [DriveInfo] {
        guard let session = DASessionCreate(kCFAllocatorDefault) else { return [] }
        let boot = bootPhysicalDisk()
        let volumesByDisk = mountedVolumes(session: session, bootDisk: boot)
        let backupMounts = timeMachineMountPoints()

        var drives: [DriveInfo] = []
        for bsd in physicalWholeDisks() {
            guard var drive = describe(bsd: bsd, session: session), drive.sizeBytes > 0 else { continue } // skips empty card-reader slots
            if drive.isVirtual && !includeDiskImages { continue }
            drive.volumes = (volumesByDisk[bsd] ?? []).sorted { $0.name < $1.name }
            drive.containsBootVolume = (bsd == boot) || drive.volumes.contains { $0.isBoot }
            drive.systemContents = SystemDetector.detect(drive: drive, partitionContents: partitionContents(bsd: bsd),
                                                         backupMounts: backupMounts)
            drive.mediaLabels = SystemDetector.mediaLabels(drive: drive)
            drives.append(drive)
        }
        // Internal/boot first, then external by name.
        return drives.sorted {
            if $0.containsBootVolume != $1.containsBootVolume { return $0.containsBootVolume }
            if $0.isInternal != $1.isInternal { return $0.isInternal }
            return $0.bsdName.localizedStandardCompare($1.bsdName) == .orderedAscending
        }
    }

    // MARK: - IOKit helpers

    static func property(_ entry: io_registry_entry_t, _ key: String, searchParents: Bool = false) -> Any? {
        if searchParents {
            let opts = IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
            return IORegistryEntrySearchCFProperty(entry, kIOServicePlane, key as CFString, kCFAllocatorDefault, opts)
        }
        return IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    static func media(forBSD bsd: String) -> io_service_t {
        guard let match = IOBSDNameMatching(kIOMainPortDefault, 0, bsd) else { return 0 }
        return IOServiceGetMatchingService(kIOMainPortDefault, match)
    }

    /// Whole IOMedia objects with no IOMedia ancestor, i.e. real devices — not
    /// APFS containers synthesized on top of a partition.
    static func physicalWholeDisks() -> [String] {
        guard let matching = IOServiceMatching("IOMedia") as NSMutableDictionary? else { return [] }
        matching["Whole"] = true
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iter) }

        var result: [String] = []
        while true {
            let svc = IOIteratorNext(iter)
            if svc == 0 { break }
            defer { IOObjectRelease(svc) }
            guard let bsd = property(svc, "BSD Name") as? String else { continue }
            if topmostWholeMedia(startingAt: svc) == bsd { result.append(bsd) }
        }
        return result
    }

    /// Walks up the registry and returns the BSD name of the highest whole IOMedia.
    /// For an APFS volume (disk3s1) this resolves to its physical store (disk0).
    static func topmostWholeMedia(startingAt start: io_registry_entry_t) -> String? {
        var best: String?
        var cur = start
        IOObjectRetain(cur)
        for _ in 0..<64 {
            if IOObjectConformsTo(cur, "IOMedia") != 0,
               (property(cur, "Whole") as? Bool) == true,
               let bsd = property(cur, "BSD Name") as? String {
                best = bsd
            }
            var parent: io_registry_entry_t = 0
            let kr = IORegistryEntryGetParentEntry(cur, kIOServicePlane, &parent)
            IOObjectRelease(cur)
            if kr != KERN_SUCCESS { return best }
            cur = parent
        }
        IOObjectRelease(cur)
        return best
    }

    /// "Content" (partition type) of every partition / container below a whole disk.
    static func partitionContents(bsd: String) -> [String] {
        let m = media(forBSD: bsd)
        guard m != 0 else { return [] }
        defer { IOObjectRelease(m) }
        var iter: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(m, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iter) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iter) }
        var out: [String] = []
        while true {
            let e = IOIteratorNext(iter)
            if e == 0 { break }
            if IOObjectConformsTo(e, "IOMedia") != 0, let c = property(e, "Content") as? String { out.append(c) }
            IOObjectRelease(e)
        }
        return out
    }

    /// Mount points of Time Machine backup destinations that are currently connected.
    static func timeMachineMountPoints() -> Set<String> {
        guard let data = HealthEngine.run("/usr/bin/tmutil", ["destinationinfo", "-X"], timeout: 4),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let dests = plist["Destinations"] as? [[String: Any]] else { return [] }
        return Set(dests.compactMap { $0["MountPoint"] as? String })
    }

    public static func physicalDisk(forBSD bsd: String) -> String? {
        let m = media(forBSD: bsd)
        guard m != 0 else { return nil }
        defer { IOObjectRelease(m) }
        return topmostWholeMedia(startingAt: m)
    }

    public static func bootPhysicalDisk() -> String? {
        var st = statfs()
        guard statfs("/", &st) == 0 else { return nil }
        let from = withUnsafeBytes(of: &st.f_mntfromname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        let bsd = from.replacingOccurrences(of: "/dev/", with: "")
        return physicalDisk(forBSD: bsd)
    }

    // MARK: - Description

    static func describe(bsd: String, session: DASession) -> DriveInfo? {
        guard let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, bsd),
              let desc = DADiskCopyDescription(disk) as? [String: Any] else { return nil }

        func str(_ key: CFString) -> String {
            (desc[key as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        func bool(_ key: CFString) -> Bool { (desc[key as String] as? Bool) ?? false }

        let media = media(forBSD: bsd)
        defer { if media != 0 { IOObjectRelease(media) } }

        let deviceChars = media != 0 ? property(media, "Device Characteristics", searchParents: true) as? [String: Any] : nil
        let protoChars = media != 0 ? property(media, "Protocol Characteristics", searchParents: true) as? [String: Any] : nil

        var serial = (deviceChars?["Serial Number"] as? String) ?? ""
        if serial.isEmpty, media != 0 {
            serial = (property(media, "USB Serial Number", searchParents: true) as? String)
                ?? (property(media, "kUSBSerialNumberString", searchParents: true) as? String) ?? ""
        }
        serial = serial.trimmingCharacters(in: .whitespacesAndNewlines)

        var solid: Bool?
        if let medium = deviceChars?["Medium Type"] as? String {
            solid = medium.localizedCaseInsensitiveContains("solid")
        }

        let proto = str(kDADiskDescriptionDeviceProtocolKey)
        let interconnect = (protoChars?["Physical Interconnect"] as? String) ?? proto
        let location = (protoChars?["Physical Interconnect Location"] as? String) ?? ""
        let model = str(kDADiskDescriptionDeviceModelKey)
        let isVirtual = location.caseInsensitiveCompare("File") == .orderedSame
            || proto.localizedCaseInsensitiveContains("Disk Image")
            || proto.localizedCaseInsensitiveContains("Virtual")
            || model.localizedCaseInsensitiveContains("Disk Image")

        let bus: DriveBus = {
            if isVirtual { return .diskImage }
            let p = interconnect.lowercased()
            if p.contains("fabric") { return .appleFabric }
            if p.contains("secure digital") || p == "sd" { return .sdCard }
            if p.contains("usb") { return .usb }
            if p.contains("thunderbolt") { return .thunderbolt }
            if p.contains("pci") || p.contains("nvme") { return .pcie }
            if p.contains("sata") || p.contains("ata") { return .sata }
            return .other
        }()

        let internalFlag = (desc[kDADiskDescriptionDeviceInternalKey as String] as? Bool)
            ?? (location.caseInsensitiveCompare("Internal") == .orderedSame)

        var info = DriveInfo(
            bsdName: bsd,
            model: model,
            vendor: str(kDADiskDescriptionDeviceVendorKey),
            revision: str(kDADiskDescriptionDeviceRevisionKey),
            serial: serial,
            sizeBytes: (desc[kDADiskDescriptionMediaSizeKey as String] as? NSNumber)?.int64Value ?? 0,
            blockSize: (desc[kDADiskDescriptionMediaBlockSizeKey as String] as? NSNumber)?.intValue ?? 512,
            bus: bus,
            isInternal: internalFlag && !isVirtual,
            isRemovableMedia: bool(kDADiskDescriptionMediaRemovableKey),
            isEjectable: bool(kDADiskDescriptionMediaEjectableKey),
            isVirtual: isVirtual,
            isSolidState: solid,
            isNVMeSMARTCapable: dh_nvme_capable(bsd) == 1,
            volumes: [],
            containsBootVolume: false
        )
        if bus == .usb || bus == .sdCard, media != 0, let sp = property(media, "Device Speed", searchParents: true) as? NSNumber {
            info.usbLinkSpeed = sp.intValue
        }
        info.isMediaWritable = (desc[kDADiskDescriptionMediaWritableKey as String] as? Bool) ?? true
        info.isATASMARTCapable = !info.isNVMeSMARTCapable && dh_ata_capable(bsd) == 1
        return info
    }

    // MARK: - Volumes

    static func mountedVolumes(session: DASession, bootDisk: String?) -> [String: [VolumeInfo]] {
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeNameKey], options: [.skipHiddenVolumes]) ?? []
        var map: [String: [VolumeInfo]] = [:]
        for url in urls {
            guard let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL),
                  let cbsd = DADiskGetBSDName(disk) else { continue }
            let bsd = String(cString: cbsd)
            guard let physical = physicalDisk(forBSD: bsd) else { continue }

            var st = statfs()
            guard statfs(url.path, &st) == 0 else { continue }
            let fsType = withUnsafeBytes(of: &st.f_fstypename) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            let bsize = Int64(st.f_bsize)
            let name = (try? url.resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? url.lastPathComponent
            let isBoot = url.path == "/"

            let vol = VolumeInfo(
                bsdName: bsd, name: name, mountPath: url.path, fileSystem: fsType,
                totalBytes: Int64(st.f_blocks) * bsize, freeBytes: Int64(st.f_bavail) * bsize,
                isReadOnly: (st.f_flags & UInt32(MNT_RDONLY)) != 0, isBoot: isBoot)
            map[physical, default: []].append(vol)
        }
        return map
    }

    /// Fresh free/total numbers for a mount point.
    public static func spaceInfo(path: String) -> (total: Int64, free: Int64)? {
        var st = statfs()
        guard statfs(path, &st) == 0 else { return nil }
        let b = Int64(st.f_bsize)
        return (Int64(st.f_blocks) * b, Int64(st.f_bavail) * b)
    }
}

/// Calls `onChange` (debounced, on the main queue) whenever a disk appears,
/// disappears, mounts or unmounts.
public final class DiskWatcher {
    private var session: DASession?
    private var pending: DispatchWorkItem?
    private let onChange: () -> Void

    public init(onChange: @escaping () -> Void) { self.onChange = onChange }

    public func start() {
        guard session == nil, let s = DASessionCreate(kCFAllocatorDefault) else { return }
        session = s
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        DARegisterDiskAppearedCallback(s, nil, { _, ctx in
            Unmanaged<DiskWatcher>.fromOpaque(ctx!).takeUnretainedValue().fire()
        }, ctx)
        DARegisterDiskDisappearedCallback(s, nil, { _, ctx in
            Unmanaged<DiskWatcher>.fromOpaque(ctx!).takeUnretainedValue().fire()
        }, ctx)
        DARegisterDiskDescriptionChangedCallback(s, nil, nil, { _, _, ctx in
            Unmanaged<DiskWatcher>.fromOpaque(ctx!).takeUnretainedValue().fire()
        }, ctx)
        DASessionSetDispatchQueue(s, .main)
    }

    public func stop() {
        if let s = session { DASessionSetDispatchQueue(s, nil) }
        session = nil
    }

    private func fire() {
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.onChange() }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: item)
    }

    deinit { stop() }
}
