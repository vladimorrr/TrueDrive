# How TrueDrive works

A technical deep dive into how TrueDrive reads SMART data on macOS, detects counterfeit capacity, benchmarks drives and scans for bad sectors. It's written for contributors and for anyone who wants to check the results before trusting them.

- [Architecture](#architecture)
- [Drive discovery](#drive-discovery)
- [Health: NVMe SMART](#health-nvme-smart)
- [Health: ATA SMART](#health-ata-smart)
- [Health scoring](#health-scoring)
- [Fake Check](#fake-check)
- [Speed test](#speed-test)
- [Surface scan](#surface-scan)
- [Safety guards](#safety-guards)

## Architecture

```
┌──────────────────────────────────────────────────────────────┐
│ TrueDrive (SwiftUI app)          truedrive-cli (CLI)       │
└───────────────┬──────────────────────────────┬───────────────┘
                │                              │
┌───────────────▼──────────────────────────────▼───────────────┐
│ DriveCore (Swift)                                            │
│   DiskEnumerator · HealthEngine · CapacityTester ·           │
│   Benchmark · SurfaceScanner                                 │
└───────┬───────────────────────────────┬──────────────────────┘
        │                               │
┌───────▼──────────────┐   ┌────────────▼─────────────────────┐
│ CDriveKit (C shim)   │   │ DiskArbitration · IORegistry ·   │
│  NVMeSMARTLib client │   │ POSIX file I/O (F_NOCACHE,       │
│  IOATASMARTInterface │   │ F_FULLFSYNC, /dev/rdiskN)        │
└──────────────────────┘   └──────────────────────────────────┘
```

| Module | Role |
|---|---|
| **CDriveKit** | A small C target that wraps the IOKit CFPlugIn interfaces (COM-style vtables are awkward from Swift). Exposes plain C functions: open a SMART client for a service, read the NVMe SMART/Health log and Identify data, read ATA SMART data/thresholds/status. |
| **DriveCore** | All logic, no UI. Discovers drives, maps volumes to physical disks, runs the engines and publishes progress. Shared by the app and the CLI and covered by unit tests. |
| **TrueDrive** | SwiftUI app: Full and Compact modes, live graphs, confirmations, popups and confirmations. |
| **truedrive-cli** | CLI with read-only commands (`list`, `health <disk>`). |

The four engines in DriveCore:

- **HealthEngine** — reads SMART (native NVMe, native ATA, or `smartctl` fallback), normalizes it and computes a score, status and list of factors.
- **CapacityTester** — the Fake Check: writes and verifies patterned test files.
- **Benchmark** — sequential and 4K random throughput.
- **SurfaceScanner**: sequential read-only scan of the raw device through a descriptor from `RawDevice` (authopen).

## Drive discovery

TrueDrive combines **DiskArbitration** and the **IORegistry**:

1. DiskArbitration provides the list of disks and volumes, mount points, file systems, `removable` / `ejectable` / `internal` flags, and hot-plug callbacks (disk appeared / disappeared / description changed).
2. Each BSD name (`diskN`, `diskNsM`) is matched to its `IOMedia` object in the IORegistry. Walking up the parent chain reaches the `IOBlockStorageDevice` and the controller (NVMe, AHCI/ATA, USB mass storage, SD card reader), which gives the transport, model, firmware, serial and which SMART interface is available.
3. **APFS volumes are mapped to physical disks.** An APFS volume (`disk3s1`) lives on a synthesized container disk (`disk3`) whose *physical store* is a partition on the real device (`disk0s2`). TrueDrive follows the container → physical store → whole disk relationship so that a volume always resolves to the physical drive it actually lives on. That mapping is also what lets the safety guards identify the drive that holds macOS.

## Health: NVMe SMART

Apple ships a user-space plug-in, **NVMeSMARTLib**, with its NVMe driver. NVMe controllers that support it advertise the plug-in in their `IOCFPlugInTypes` dictionary under the type UUID:

```
AA0FA6F9-C2D6-457F-B10B-59A13253292F
```

CDriveKit finds the service advertising that UUID, creates the plug-in with `IOCreatePlugInInterfaceForService`, queries the SMART interface, and calls it to read the **SMART / Health Information log page (Log Identifier 02h)** and the controller **Identify** data. This works without root, without kernel extensions and without smartmontools, for the internal SSD of Apple Silicon and Intel Macs and for most Thunderbolt NVMe enclosures. (USB NVMe enclosures go through a USB bridge and don't expose this interface.)

### SMART / Health log fields used

All multi-byte values are little-endian. Offsets are from the start of the 512-byte log page, per the NVM Express Base Specification.

| Bytes | Field | Notes |
|---|---|---|
| 0 | Critical Warning | Bit 0 spare below threshold · bit 1 temperature · bit 2 reliability degraded · bit 3 media read-only · bit 4 volatile backup failed |
| 1–2 | Composite Temperature | Kelvin; displayed as °C (K − 273) |
| 3 | Available Spare | % |
| 4 | Available Spare Threshold | % |
| 5 | Percentage Used | % of rated endurance; may exceed 100 |
| 32–47 | Data Units Read | 128-bit; 1 unit = 1,000 × 512 bytes |
| 48–63 | Data Units Written | 128-bit; 1 unit = 1,000 × 512 bytes |
| 64–79 | Host Read Commands | 128-bit |
| 80–95 | Host Write Commands | 128-bit |
| 96–111 | Controller Busy Time | minutes |
| 112–127 | Power Cycles | |
| 128–143 | Power On Hours | |
| 144–159 | Unsafe Shutdowns | |
| 160–175 | Media and Data Integrity Errors | |
| 176–191 | Number of Error Information Log Entries | |
| 192–195 | Warning Composite Temperature Time | minutes |
| 196–199 | Critical Composite Temperature Time | minutes |
| 200–215 | Temperature Sensors 1–8 | 2 bytes each, Kelvin; 0 = not implemented |

128-bit counters are read as two 64-bit halves; values that overflow 64 bits are clamped for display (no real drive gets there).

## Health: ATA SMART

For SATA drives, macOS exposes the public **IOATASMARTInterface** (`IOATASMARTLib`) on devices whose IORegistry entry is marked SMART-capable — typically internal SATA drives on Intel Macs and some docks. CDriveKit uses it to:

- check the **SMART return status** (overall PASSED / FAILED),
- read the 512-byte **SMART data** block (30 attribute entries of 12 bytes: ID, flags, current value, worst value, 6-byte raw value),
- read the **SMART thresholds** block.

Attributes are shown with their standard names where known, and with vendor-specific raw-value decoding for common ones (temperature, power-on hours, etc.).

### smartmontools fallback

If neither native interface is available and `smartctl` is installed (e.g. via Homebrew), HealthEngine runs `smartctl -a -j /dev/diskN` and parses the JSON output. This can add support for USB enclosures with SAT pass-through. TrueDrive never requires smartmontools and never installs it.

## Health scoring

### NVMe

```
score = 100 − percentageUsed                (clamped to 0…100)
if availableSpare < availableSpareThreshold → score = min(score, 10)
if reliabilityDegraded or mediaReadOnly     → score = min(score, 5)
if mediaErrors > 100  → score −= 25
elif mediaErrors > 10 → score −= 15
elif mediaErrors > 0  → score −= 10
if temperatureWarning → score −= 5
```

- **BAD** — a cap was applied, or score ≤ 10
- **CAUTION** — any warning (critical-warning bits, media errors, temperature), or score < 30
- **GOOD** — otherwise

### ATA

- Base: the first **life-remaining** attribute present, checked in the order `231` (SSD Life Left), `202` (Percent Lifetime Remaining), `169` (Remaining Life), `233` (Media Wearout Indicator), `177` (Wear Leveling Count) — using the normalized value. Drives without any of these (e.g. hard drives) start at 100.
- Penalties for non-zero raw counts of **Reallocated Sectors** (`5`), **Current Pending Sectors** (`197`), **Offline Uncorrectable** (`198`) and **Reported Uncorrectable** (`187`), larger for higher counts.
- **BAD** if any attribute is at or below its non-zero threshold, or the SMART overall status is FAILED.

Every rule that changes the score is recorded as a **factor** and shown in the UI, so the number is never a black box.

## Fake Check

### Why it works

A counterfeit drive's controller reports a fake capacity. Writes beyond the real flash are either discarded, or — most commonly — **wrapped around** to the start, silently overwriting earlier data. Reading data back is the only reliable test: a genuine drive returns exactly what was written, everywhere.

### Test files

- Test files are written into `TrueDrive-FakeCheck.noindex/` at the root of the volume (the `.noindex` suffix keeps Spotlight from indexing them).
- Each file is **1 GiB**, which stays under the FAT32 4 GiB file-size limit. The last file is shorter to fill the remaining free space (minus a small safety margin).
- Files are written and read with `F_NOCACHE` (bypass the unified buffer cache) and flushed with `F_FULLFSYNC` (ask the device to commit its own write cache), so verification reads come from the media, not from RAM.
- A **manifest** file records the run's seed, the file list and progress. It's padded to **4 KiB** so it can be rewritten **in place** — even when the disk is completely full, which is exactly the state of the disk during a test. The manifest is what lets an interrupted run be verified later or cleaned up.

### Block format

Every file is a sequence of 4 KiB blocks, each 512 little-endian `u64` words. `index` is the block's global position across all test files.

| Word(s) | Content |
|---|---|
| `0` | `index` |
| `1` | `seed ^ MAGIC`, where `MAGIC` is a fixed 64-bit build signature (`TestPattern.magic`) |
| `2 … 511` | 510 words of **xorshift64** output, seeded with `splitmix64(seed ^ (index × 0xD6E8FEB86659FD93))` |

The seed is a fresh random 64-bit value per run. Because every block's content is a pure function of `(seed, index)`, verification needs no stored copy of the data, and no two blocks — within a run or across runs — look alike.

### Classification

On read-back, each block is compared with the expected content for its position:

| Result | Meaning |
|---|---|
| **OK** | All 4,096 bytes match. |
| **Aliased** | The block is a valid block from this run (correct `seed ^ MAGIC`, payload matches its own header), but for a **different** `index`. This is the signature of a wrap-around fake. |
| **Corrupted** | Readable but doesn't match (zeros, `0xFF`, garbage, partial damage). |
| **Unreadable** | The read returned an I/O error. |

### Verdict

```
if badBytes == 0                              → GENUINE
else if aliasedBlocks > 0                     → FAKE
else if badFraction > 5%
     and failures form a contiguous tail
         (< 2% of blocks after the first bad one are OK)
                                              → FAKE
else                                          → DAMAGED
```

The contiguous-tail rule catches fakes that discard writes past the real capacity instead of wrapping (everything after a point reads back wrong), while scattered errors on a genuine-capacity drive are reported as **DAMAGED** (failing flash, bad card, or a flaky reader).

**Estimated real capacity** = space already used on the volume before the test + bytes verified **OK**.

### Speed and time

The write phase and the verify phase each report live throughput, average and peak. The time estimate is simply `bytes ÷ current write speed + bytes ÷ current read speed`, refined as the test runs. The app holds a power assertion so the Mac doesn't sleep mid-test.

## Speed test

- A temporary file is created in free space on the selected volume and removed afterwards.
- All I/O uses `F_NOCACHE`. The buffer is filled with **random, incompressible** data.
- **Sequential write / read:** 8 MiB blocks over the whole test size (256 MB, 1 GB or 4 GB). Throughput = bytes ÷ elapsed time, sampled for the live graph.
- **4K random write / read:** 4 KiB transfers at 4 KiB-aligned random offsets within the file, one outstanding request at a time (**QD1**). Reported as MB/s and **IOPS**.
- Writes are flushed with `F_FULLFSYNC` before the clock stops, so the drive's write cache can't hide the real cost.

Results reflect the whole path — drive, enclosure/bridge, cable, port and hub. A slow reader or USB 2.0 port caps any drive behind it.

## Surface scan

### Raw device access (authopen)

Reading `/dev/rdiskN` requires administrator rights. TrueDrive doesn't run anything as root. It launches Apple's `/usr/libexec/authopen -stdoutpipe /dev/rdiskN` with its stdout connected to a UNIX socket. `authopen` shows the standard macOS password prompt, opens the device **read-only**, and passes the open file descriptor back with `SCM_RIGHTS`; `dh_recv_fd` in CDriveKit receives it. TrueDrive never sees the password, and the descriptor is closed when the scan ends.

Reads start at 1 MiB and switch to 8 MiB once the drive has read 32 MiB faster than 250 MB/s, so fast SSDs are scanned at full speed. When a read fails, the region is re-read in 64 KiB pieces and only failing pieces are read sector by sector, so a bad area can't stall the scan for hours.

### Scan and slow-block detection

The device is read sequentially in **1 MiB** chunks, each timed individually.

- **Unreadable:** a chunk that returns an I/O error is re-read sector by sector to pinpoint the exact failing **LBAs**; the first 1,000 are listed.
- **Slow thresholds** adapt to the drive's own speed. After **16 warm-up reads**, the baseline is the **median of the last 128 good reads**:

| Class | Read time per 1 MiB chunk |
|---|---|
| Good | at or below the slow threshold |
| **Slow** | > `max(4 × median, median + 50 ms)` |
| **Very slow** | > `max(12 × median, 250 ms)` |

The absolute floors (+50 ms, 250 ms) stop very fast SSDs from being flagged for trivial jitter; the multipliers keep slow media like SD cards from being flagged everywhere. Slow regions on a hard drive often indicate weak sectors that the drive is retrying — worth watching even if they're still readable.

## Safety guards

Write-capable engines (CapacityTester, Benchmark) refuse to run when the target:

- is on the physical drive that holds the running macOS system (resolved through the APFS mapping above),
- is a disk image (`.dmg`, sparse bundle, RAM disk),
- is a fixed internal drive (by default),
- is not a mounted, writable file system.

They create files only inside their own folder / temporary file and delete them when done, and nothing makes network connections.

## Erase, fix and repair

These are the only operations that change a drive beyond test files. All go through Apple's `diskutil` (`eraseDisk`, `partitionDisk`, `repairVolume`, `eject`), run as the user. If macOS denies permission, TrueDrive falls back to the standard administrator prompt with the same, validated arguments.

Safety layers, in order:

1. **Policy** (`DriveInfo.writeBlock(policy:)`): the running macOS drive is always blocked. Disk images and write-protected media (`DAMediaWritable = false`) are blocked. Fixed internal drives and drives containing an OS or backup are blocked unless the user turns those switches off (each needs a 3-second hold).
2. **OS / backup detection**: a mounted volume with `System/Library/CoreServices/SystemVersion.plist` (macOS), `Windows/System32` (Windows) or `Backups.backupdb` (Time Machine, HFS+), a mount point listed by `tmutil destinationinfo` (Time Machine, APFS), a Windows Recovery partition (`DE94BBA4-…`) or Linux partition types (`0FC63DAF-…`, root and swap GUIDs, MBR `Linux`).
3. **UI**: options step → review step that lists the volumes, used space and files found → `HoldToConfirmButton` (3 s). The hold has no keyboard shortcut or instant accessibility action. It cancels on release, on dragging off the button, on app deactivation or when the view goes away, and fires at most once per press.
4. **Re-identification**: right before `diskutil` runs, `DiskFormatter.revalidate` re-enumerates the drives and requires the same model, serial and size at that BSD name, and re-applies the policy.

**Fix fake drive** uses `diskutil partitionDisk /dev/diskN 2 MBR <FAT32|ExFAT> NAME <size>B "Free Space" UNUSED R`. The size is the Fake Check's verified capacity (space used before the test + verified-OK bytes, never past the first failure), minus 5% (at least 64 MB), rounded down to 1 MiB. MBR is deliberate: GPT keeps a backup header in the last sectors of the disk, which on a fake drive wraps around onto real storage.

## Live activity, read-only speed test, USB link

- **Live activity** reads the `Statistics` dictionary (`Bytes (Read)`, `Bytes (Write)`, …) of the drive's `IOBlockStorageDriver` once per second and shows the difference. Read-only, no permissions needed.
- **Read-only speed test** (protected drives) picks the largest readable files on the volume (for the macOS volume: the dyld shared cache, frameworks and apps), reads up to 1 GB sequentially with `F_NOCACHE` and 8 MiB requests, then does 4 seconds of random 4 KiB reads in the same files. Nothing is written.
- **USB link speed** is the `Device Speed` property of the `IOUSBHostDevice` above the drive (2 = USB 2.0 480 Mb/s, 3 = 5 Gb/s, 4 = 10 Gb/s, 5 = 20 Gb/s).
- **Fake Check** fills and verifies 16 MiB chunks using all CPU cores, so test-data generation and checking run at many GB/s and the drive itself is the only limit.
