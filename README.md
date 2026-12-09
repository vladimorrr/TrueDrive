
<div align="center">

<img src="docs/images/icon.png" width="128" alt="TrueDrive app icon">

# TrueDrive

**Free drive health checker, fake capacity tester, speed test and bad sector scanner for macOS: SSDs, hard drives, USB flash drives and SD cards. Source code on GitHub.**

[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-0A84FF?logo=apple&logoColor=white)](#download--install)
[![Apple Silicon + Intel](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-5AC8FA)](#download--install)
[![Windows 10 & 11: coming soon](https://img.shields.io/badge/Windows%2010%20%26%2011-coming%20soon-8A94A3?logo=windows&logoColor=white)](#compatibility)
[![Swift](https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white)](#build-from-source)
[![License: PolyForm Noncommercial](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0-4FA3E0)](LICENSE)
[![Latest release](https://img.shields.io/github/v/release/vladimorrr/TrueDrive?color=4FA3E0)](https://github.com/vladimorrr/TrueDrive/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/vladimorrr/TrueDrive/total?color=4FA3E0)](https://github.com/vladimorrr/TrueDrive/releases)
[![GitHub stars](https://img.shields.io/github/stars/vladimorrr/TrueDrive?style=social)](https://github.com/vladimorrr/TrueDrive/stargazers)

[**Download**](https://github.com/vladimorrr/TrueDrive/releases/latest) · [**Features**](#features) · [**How to use**](#how-to-use) · [**FAQ**](#faq)

</div>

---

TrueDrive is a native Mac app that does the jobs of **CrystalDiskInfo**, **H2testw / f3**, a **disk speed test** and a **bad sector scanner** in one small window. Check SSD health on your Mac with S.M.A.R.T. data (NVMe and SATA), find out whether a USB flash drive or SD card is a **fake with inflated capacity**, benchmark real read/write speed, and scan any drive for unreadable or slow sectors — without kernel extensions, accounts or telemetry.

<p align="center">
  <img src="docs/images/hero.png" width="100%" alt="TrueDrive on macOS showing SSD health at 99% GOOD with temperature, power-on hours, data written and SMART details">
</p>

## Why TrueDrive?

- **One lightweight native app instead of four tools.** Health check, fake capacity test, speed test and surface scan — built with SwiftUI, universal binary for Apple Silicon and Intel.
- **Private by design.** No telemetry, no network access, no accounts, no ads.
- **Free, with public source code.** Read every line, build it yourself. Licensed for personal and non-commercial use, so nobody can resell it.
- **Read-only by default.** Health checks and surface scans never write to your drive. Tests that write only ever use new temporary files in free space.

## Take a tour

<table>
  <tr>
    <td width="50%"><img src="docs/images/fake-check.png" alt="TrueDrive Fake Check verifying a USB flash drive with progress, time left and a live speed graph"></td>
    <td width="50%"><img src="docs/images/speed-test.png" alt="TrueDrive speed test results in dark mode with sequential and 4K random read and write speeds"></td>
  </tr>
  <tr>
    <td align="center"><b>Fake Check</b><br><sub>Spots counterfeit USB sticks and SD cards, with live progress and time left</sub></td>
    <td align="center"><b>Speed Test</b><br><sub>Real read and write speeds, plus a warning when a slow USB port holds you back</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/surface-scan.png" alt="TrueDrive surface scan map showing good, slow and unreadable areas of a drive"></td>
    <td width="50%"><img src="docs/images/new-device.png" alt="TrueDrive new device popup with quick actions for a newly connected USB drive"></td>
  </tr>
  <tr>
    <td align="center"><b>Surface Scan</b><br><sub>Maps every sector: good, slow or unreadable. Read-only.</sub></td>
    <td align="center"><b>Plug and go</b><br><sub>New drives pop up with one-click Health, Fake Check, Speed and Scan</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/erase.png" alt="TrueDrive erase and format dialog with exFAT, FAT32, APFS and Mac OS Extended options"></td>
    <td width="50%"><img src="docs/images/settings.png" alt="TrueDrive settings with appearance, notifications, safety and privacy options"></td>
  </tr>
  <tr>
    <td align="center"><b>Safe Erase / Format</b><br><sub>Smart defaults, a review step and a 3-second hold</sub></td>
    <td align="center"><b>Settings</b><br><sub>Light and dark, °C/°F, notifications and safety switches</sub></td>
  </tr>
</table>

<p align="center">
  <img src="docs/images/compact.png" width="100%" alt="TrueDrive compact mode in light and dark: a small, tall window with the drive picker and tabs">
  <br><b>Compact mode</b><br><sub>The whole app in a small, tall window that sits next to your other apps. One click to switch.</sub>
</p>

## Features

### Health check (S.M.A.R.T.) — CrystalDiskInfo-style SSD health for Mac

- **Health % ring** with a clear status: **GOOD / CAUTION / BAD / UNKNOWN**, like CrystalDiskInfo.
- **Native NVMe SMART** for the internal SSD of Apple Silicon and Intel Macs and for Thunderbolt NVMe enclosures — no smartmontools, no kernel extensions, **no admin password**.
- **Native ATA SMART** for SATA SSDs and hard drives (Intel Macs and some docks).
- **Optional smartmontools fallback** — if `smartctl` is installed via Homebrew, TrueDrive uses it for additional drives (for example some USB bridges).
- Shows **temperature** (live, with history graph), **power-on hours**, **power cycles**, **data read / written (TBW)**, **unsafe shutdowns**, **media errors**, **available spare**, **percentage used**, firmware, model and serial number (serial hidden by default, so screenshots are safe to share).
- **Explains the score** — a list of the factors that raised or lowered it, so you know *why* a drive is CAUTION.
- **Full raw data**: complete NVMe SMART / Health log table or ATA attribute table (ID, value, worst, threshold, raw).

<details>
<summary><b>How the health score is calculated</b></summary>

**NVMe drives**

| Rule | Effect |
|---|---|
| Base score | `100 − Percentage Used` |
| Available spare below the drive's threshold | score capped at **10** |
| NVM subsystem reliability degraded, or media in read-only mode | score capped at **5** |
| Media & data integrity errors `> 0` / `> 10` / `> 100` | **−10** / **−15** / **−25** |
| Temperature warning active | **−5** |

Status: **BAD** if any cap applied or score ≤ 10 · **CAUTION** if any warning or score < 30 · otherwise **GOOD**.

**ATA (SATA) drives**

- Starts from the drive's **life-remaining** attribute, whichever it reports: `231`, `202`, `169`, `233` or `177`.
- Penalties for **Reallocated Sectors** (`5`), **Current Pending Sectors** (`197`), **Offline Uncorrectable** (`198`) and **Reported Uncorrectable** (`187`).
- Any attribute at or below its threshold, or a SMART overall status of **FAILED** → **BAD**.

Drives that don't expose SMART at all (most USB flash drives and SD cards) show **UNKNOWN** — that's not a fault, it just means there's no data to read. Use Fake Check and Surface Scan for those.

</details>

### Fake Check — counterfeit capacity test (H2testw / f3 for Mac, with a GUI)

Fake USB sticks and SD cards report a large capacity (say 1 TB) but only store a fraction of it; data written past the real size silently overwrites earlier data. Fake Check finds out for sure.

- **Fills free space with unique, verifiable 4 KiB blocks.** Each block is stamped with its own position and a per-run random seed; the rest is pseudo-random data that can be regenerated for verification.
- **Bypasses the cache.** Writes and reads use uncached I/O (`F_NOCACHE`) and `F_FULLFSYNC`, so data really goes to the device and really comes back from it — not from RAM.
- **Reads every byte back** and classifies each block as **OK**, **corrupted**, **aliased** (contains data from another position — the wrap-around trick fake drives use) or **unreadable**.
- **Clear verdict:** **GENUINE**, **FAKE** (with an estimate of the real usable capacity) or **DAMAGED**.
- **Works through the file system**, so existing files are not deleted. It uses only free space and removes its test files automatically when done. Test files live in a `TrueDrive-FakeCheck.noindex` folder, so Spotlight ignores them.
- **Interrupted run?** Leftover test files can be verified later — for maximum certainty, unplug and replug the drive first — or deleted with one click.
- **Live progress**: step 1 writing / step 2 verifying, time remaining, live speed graph, average and peak speed, temperature (if the drive reports one).
- Keeps your Mac awake during long tests.

> [!WARNING]
> On a **fake** drive, writing past its real capacity can overwrite files that are already on it — that's exactly how fakes behave. If the drive already contains data, TrueDrive warns you and requires a **3-second press-and-hold** to confirm. Best practice: **back up first, or test an empty drive.**

### Speed test — disk benchmark for Mac

- **Sequential read / write** with 8 MiB blocks.
- **4K random read / write** at queue depth 1, shown in MB/s and **IOPS**.
- **Uncached I/O**, so results reflect the drive, not your Mac's RAM.
- **Incompressible data**, so controllers that compress can't inflate the numbers.
- Choose a test size: **256 MB / 1 GB / 4 GB**. The temporary file is deleted afterwards.
- Live speed graph while the test runs.

### Surface scan — bad sector / bad block scan

- **Read-only** scan of every sector of the whole device.
- **Color map** of the drive: good / slow / very slow / unreadable.
- **Exact LBA list** of unreadable sectors (first 1,000).
- **Adaptive slow-block detection**, measured against the drive's own median speed — so a slow SD card isn't flagged everywhere and a fast SSD's hiccups aren't hidden.
- **Fast on fast drives**: switches to large reads once a drive proves quick, so a 1 TB USB SSD at ~1,000 MB/s scans in about 17 minutes.
- Raw disk access on macOS requires admin rights: TrueDrive uses Apple's own `authopen` with the **standard macOS password prompt** to get a **read-only** handle to the disk. Nothing runs as root and nothing is written.

### Erase / Format — with guard rails

- Format USB drives, SD cards and external disks as **exFAT**, **FAT32**, **APFS** or **Mac OS Extended**, with **MBR** or **GUID** partition maps.
- Smart defaults: **FAT32 for cards and sticks up to 32 GB, exFAT above** (the SD card standard), MBR for best compatibility with cameras, TVs and Windows.
- Two steps and a **3-second press-and-hold**: choose options → review exactly what will be erased (volume names, used space, files found) → hold to erase. The hold can't be triggered by a stray click, a keypress or by dragging off the button.
- Right before erasing, TrueDrive **re-identifies the drive** (model, serial, size). If the disk number now points at a different device, nothing is erased.

### Fix a fake drive — shrink it to its real size

When Fake Check finds a counterfeit, TrueDrive can **repartition the drive so only its real, working capacity is used** (like `f3fix`), leaving the fake part unallocated so files can't silently vanish. The size comes straight from the Fake Check result (minus a 5% safety margin), so the fix itself takes seconds. Run Fake Check again afterwards to confirm.

### Live activity and a read-only speed test

- **Live activity**: what macOS is reading from and writing to any drive right now, straight from the system's own I/O counters. No test, no writes, no password.
- **Read-only speed test** for protected drives (including the Mac's own SSD): measures read speed from files already on the drive, with the cache bypassed. Nothing is written.
- **USB link detection**: shows the negotiated USB speed and warns when a USB 2.0 port, hub or adapter is capping your results.
- Stop a speed test early and you still get the **best speed reached** for the unfinished pass.

### Little things

- **New device popup**: plug in a drive, stick or card and a card slides up with one-click Health, Fake Check, Speed and Scan.
- **Right-click any drive** (or use the ••• button): check health, run a test, Show in Finder, Copy drive info, Eject, Erase / Format, Fix fake capacity.
- **Write-protected detection**: flash drives that have locked themselves read-only (a common end-of-life failure) are flagged **BAD**, and SD cards with the lock switch on are explained.
- **Repair Volume** (Disk Utility "First Aid") for drives macOS mounted read-only after an unsafe eject — without erasing anything.
- **Notifications** when a long test finishes while TrueDrive is in the background; the Mac stays awake during tests.
- **Built-in settings panel** (⌘,): theme, compact mode, keep window on top, °C / °F, popups, notifications, safety switches, privacy.

### Works with

Internal Apple SSDs, NVMe (PCIe / Thunderbolt), SATA SSDs and hard drives, USB hard drives and SSDs, **USB flash drives**, **SD / microSD cards** (built-in or USB reader), and CF / CFexpress cards via readers.

| Device type | Health (SMART) | Fake Check | Speed test | Surface scan |
|---|:---:|:---:|:---:|:---:|
| Internal NVMe (Apple Silicon / Intel) | ✅ | — ¹ | — ¹ | ✅ |
| Thunderbolt NVMe | ✅ | ✅ | ✅ | ✅ |
| Internal SATA SSD / HDD | ✅ | ✅ ² | ✅ ² | ✅ |
| USB SSD / HDD | ⚠️ ³ | ✅ | ✅ | ✅ |
| USB flash drive | ❌ ⁴ | ✅ | ✅ | ✅ |
| SD / microSD / CF / CFexpress card | ❌ ⁴ | ✅ | ✅ | ✅ |

<sub>¹ Fake Check and Speed test are disabled on the drive that holds macOS. ² Disabled by default on fixed internal drives. ³ Most USB bridges block SMART pass-through on macOS; smartmontools may help with some enclosures. ⁴ These devices have no SMART — use Fake Check and Surface Scan instead.</sub>

### Compact & full window modes

- **Full mode** with a sidebar of all drives, or **Compact mode** with a drive menu for a small always-handy window.
- Light / dark toggle and a calm light-blue accent.
- **Hot-plug detection** — drives appear and disappear automatically as you connect them.

## Safety first

| | What it does to your drive |
|---|---|
| **Health check** | Read-only. Queries the drive's SMART data. |
| **Surface scan** | Read-only. Opens the raw device for reading only; nothing is written. |
| **Fake Check** & **Speed test** | Write only **new temporary files into free space** on the volume you choose, then delete them. |

| **Erase / Format**, **Fix fake drive** | Erase the selected drive after a two-step confirmation and a 3-second hold. |
| **Repair Volume** | Non-destructive file system repair (First Aid). |

- **The drive running macOS is always protected.** It can never be written to, tested with write tests or erased, and no setting changes that.
- Also protected by default: **fixed internal drives** and drives that contain **Windows, Linux, a macOS installation or a Time Machine backup**. Each of these switches can be turned off in Settings › Safety, which needs a 3-second hold.
- **Disk images** and **write-protected** drives are never written to.
- Every erase re-checks the drive's identity immediately before running.
- **No network access, no telemetry.** Nothing leaves your Mac.

See [SECURITY.md](SECURITY.md) for details and how to report a problem.

## Download & install

1. Download **`TrueDrive-1.0.0.dmg`** from the [latest release](https://github.com/vladimorrr/TrueDrive/releases/latest) (one universal app for Apple Silicon and Intel, about 2 MB).
2. Open it and drag **TrueDrive** into **Applications**.
3. Open TrueDrive from Applications. The first time, macOS asks you to confirm (see below).

<p align="center"><img src="docs/images/installer.png" width="520" alt="The TrueDrive installer: drag TrueDrive into Applications"></p>

> [!NOTE]
> TrueDrive is free and isn't notarized by Apple (that needs a paid developer account), so macOS asks you to confirm the first launch:
> - **macOS 15 Sequoia and later:** open TrueDrive once, click **Done**, then go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to TrueDrive.
> - **macOS 13–14:** **right-click (Control-click)** TrueDrive in Applications → **Open** → **Open**.
>
> Or run this once in Terminal:
> ```sh
> xattr -dr com.apple.quarantine /Applications/TrueDrive.app
> ```
> You only need to do this once. Every release ships with a SHA-256 checksum, and you can always [build it from source](#build-from-source) in about a minute.

**Requirements:** macOS 13 Ventura or later, Apple Silicon or Intel.

## Build from source

**Requirements:** macOS 13+, Xcode 15+ *or* the Command Line Tools with Swift 5.9+.

```sh
git clone https://github.com/vladimorrr/TrueDrive.git
cd TrueDrive

swift build -c release        # build everything
./scripts/build-app.sh        # → dist/TrueDrive.app (universal binary)
./scripts/make-dmg.sh         # → dist/TrueDrive-<version>.dmg
```

For development:

```sh
swift run TrueDrive         # run the app
./scripts/test.sh             # run unit tests (works with Xcode or Command Line Tools)
```

There's also a small command-line tool (read-only commands):

```sh
swift run truedrive-cli list            # list drives
swift run truedrive-cli health disk0    # SMART health for a disk
```

## How to use

Pick a drive in the **sidebar** (Full mode) or the **drive menu** (Compact mode), choose a tab, and press **Start**.

<details open>
<summary><b>Check SSD / hard drive health</b></summary>

1. Select the drive.
2. Open the **Health** tab — the health ring, status and key values appear immediately.
3. Check the list of score factors to see *why* the drive got its rating, and open the raw SMART table for every value.

</details>

<details>
<summary><b>Test a USB flash drive or SD card for fake capacity</b></summary>

1. Back up anything on the drive (or use an empty one).
2. Select the drive and open the **Fake Check** tab.
3. Press **Start** (press and hold for 3 seconds if the drive already has data).
4. Wait for step 1 (writing) and step 2 (verifying) to finish, then read the verdict: **GENUINE**, **FAKE** or **DAMAGED**.

> [!TIP]
> - For the most reliable result, test a **freshly formatted, empty** drive. Use **exFAT** if you also use it on Windows or cameras.
> - Fake Check takes time: roughly **capacity ÷ write speed + capacity ÷ read speed**. Example: a 64 GB card at 20 MB/s write and 80 MB/s read takes about **1 h 10 min**.
> - Unplugging and replugging the drive before verifying (resume from leftover test files) rules out any caching in the reader.

</details>

<details>
<summary><b>Run a disk speed test</b></summary>

1. Select the drive and open the **Speed** tab.
2. Choose a test size (256 MB / 1 GB / 4 GB). Larger sizes are more representative for drives with big caches.
3. Press **Start**. Sequential and 4K random results appear as each pass finishes.

</details>

<details>
<summary><b>Fix a fake USB stick or SD card</b></summary>

1. Run **Fake Check**. If the verdict is **FAKE**, press **Fix Drive (Shrink to Real Size)…** (or right-click the drive › **Fix Fake Capacity…**).
2. Pick a name and format, review, and hold to confirm. The drive is erased and repartitioned to its real size in a few seconds.
3. Run **Fake Check** again. It should now report **GENUINE**.

</details>

<details>
<summary><b>Erase / format a drive</b></summary>

1. Right-click the drive in the sidebar (or press **•••**) › **Erase / Format…**
2. Choose a name, format and partition scheme. The recommended choice is preselected.
3. Review what will be erased, then **press and hold** for 3 seconds.

</details>

<details>
<summary><b>Scan for bad sectors</b></summary>

1. Select the drive and open the **Surface Scan** tab.
2. Press **Start** and enter your macOS password when asked (needed once for read-only raw access).
3. Watch the color map fill in. Unreadable sectors are listed by LBA when the scan completes.

</details>

## Comparison

How TrueDrive compares to popular tools (as of this writing — corrections welcome):

| | TrueDrive | CrystalDiskInfo | DriveDx | H2testw | f3 | Blackmagic Disk Speed Test |
|---|:---:|:---:|:---:|:---:|:---:|:---:|
| macOS native | ✅ | ❌ Windows | ✅ | ❌ Windows | ⚠️ CLI (Homebrew) | ✅ |
| Free | ✅ | ✅ | ❌ paid | ✅ | ✅ | ✅ |
| Source code available | ✅ | ✅ | ❌ | ❌ | ✅ | ❌ |
| SMART health | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| Fake capacity test | ✅ | ❌ | ❌ | ✅ | ✅ | ❌ |
| Speed test | ✅ | ❌ ¹ | ❌ | ⚠️ ² | ⚠️ ² | ✅ |
| Surface scan | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ |
| No kernel extension | ✅ | n/a | ⚠️ ³ | n/a | ✅ | ✅ |

<sub>¹ Available separately as CrystalDiskMark. ² Reports write/read speed as a by-product of the capacity test. ³ Uses an optional driver for SMART on USB drives.</sub>

Each of these tools is excellent at what it does. TrueDrive's goal is to bring the most useful parts together in one free, native Mac app with public source code.

## FAQ

<details>
<summary><b>How do I check SSD health on a Mac?</b></summary>

Open TrueDrive and select your drive — the Health tab shows a health percentage, a GOOD / CAUTION / BAD status, wear (percentage used), temperature, power-on hours, data written (TBW) and any media errors. For the internal SSD of an Apple Silicon or Intel Mac it reads NVMe SMART data natively, with no admin password and no extra software. (macOS's own Disk Utility and `diskutil info` only show a pass/fail "SMART Status".)

</details>

<details>
<summary><b>How do I know if my SD card or USB flash drive is fake?</b></summary>

Run **Fake Check**. It fills the free space with uniquely numbered blocks and reads every one back. A genuine drive returns all of them intact; a fake drive returns corrupted or *aliased* blocks (data from another position) once you pass its real capacity. You get a **GENUINE / FAKE / DAMAGED** verdict and, for fakes, an estimate of the real usable capacity.

</details>

<details>
<summary><b>Is there CrystalDiskInfo for Mac?</b></summary>

CrystalDiskInfo itself is Windows-only. TrueDrive offers a similar experience on macOS: a health percentage, GOOD / CAUTION / BAD status, temperature, power-on hours, total host reads/writes and the full SMART attribute table — natively, for NVMe and SATA drives.

</details>

<details>
<summary><b>Is there H2testw for Mac? Is there a GUI for f3?</b></summary>

H2testw is Windows-only, and f3 is a command-line tool (available on Mac via Homebrew). TrueDrive's **Fake Check** uses the same proven approach — write verifiable data to all free space, then read it back — in a native Mac app with live progress, a speed graph and a clear verdict.

</details>

<details>
<summary><b>Why does my USB drive or SD card show UNKNOWN health?</b></summary>

USB flash drives and SD cards don't implement S.M.A.R.T., so there is nothing to read. Many USB enclosures for SSDs and hard drives also block SMART commands on macOS. UNKNOWN means "no data", not "bad". Use **Fake Check** and **Surface Scan** to test these drives — and if you have an enclosure that supports SAT pass-through, installing smartmontools (`brew install smartmontools`) may let TrueDrive read it.

</details>

<details>
<summary><b>Will the Fake Check erase my files?</b></summary>

No — it works through the file system, writes only new test files into free space and deletes them afterwards. **However**, on a *fake* drive, writing past the real capacity can overwrite existing data, because that's how fake drives work. TrueDrive warns you if the drive contains data and asks you to press and hold to confirm. Back up first or test an empty drive.

</details>

<details>
<summary><b>Why does Surface Scan ask for my password?</b></summary>

macOS only lets administrators read a disk's raw device (`/dev/rdiskN`), which is needed to scan every sector. TrueDrive asks macOS's built-in `authopen` tool for a **read-only** handle, using the standard password prompt. TrueDrive never sees your password, nothing runs as root, and nothing is written.

</details>

<details>
<summary><b>Are the speed results accurate?</b></summary>

Yes. TrueDrive uses uncached I/O so results reflect the drive, not RAM, and incompressible data so compressing controllers can't inflate them. Expect normal run-to-run variance of a few percent. Keep in mind that the **USB port, cable, hub or card reader** is often the real bottleneck — a fast SD card in a USB 2.0 reader will never exceed ~40 MB/s.

</details>

<details>
<summary><b>Does it work on Intel Macs and older macOS versions?</b></summary>

Yes. TrueDrive is a universal app for Apple Silicon and Intel Macs running macOS 13 Ventura or later. Internal SSD health works on Apple Silicon, on Intel Macs with Apple's T2 NVMe SSDs, and on older Intel Macs with SATA drives.

</details>

<details>
<summary><b>Is there a Windows version? Does it work on Windows 10 or 11?</b></summary>

A native Windows 10 and 11 version is coming soon. Star or watch the repo to be notified when it's released.

</details>

<details>
<summary><b>Does it send any data anywhere?</b></summary>

No. TrueDrive has no network access, no telemetry, no analytics and no accounts. Everything stays on your Mac — and the source code is here for you to verify.

</details>

## Compatibility

| | Supported |
|---|---|
| **macOS** | 13 Ventura, 14 Sonoma, 15 Sequoia, 26 Tahoe and later |
| **Macs** | Apple Silicon (M1–M5) and Intel, one universal app |
| **Internal SSD health** | Apple Silicon, T2 Intel Macs (NVMe), older Intel Macs with SATA SSDs/HDDs |
| **Windows 10 & 11** | Coming soon |
| **Linux** | Not yet |

## Report a bug or request a feature

- **Bugs & drive reports**: [open an issue](https://github.com/vladimorrr/TrueDrive/issues/new/choose). There's a template for "my drive reports health incorrectly".
- In the app, **About › Copy Diagnostics** copies your macOS version, Mac model and a drive summary (no serial numbers) to paste into the issue.
- **Security problems**: please report privately, see [SECURITY.md](SECURITY.md).

## Roadmap

- [ ] Quick fake-capacity probe (minutes instead of hours, erases the drive)
- [ ] **Windows 10 & 11 version: coming soon** (native, with the same safety rules)
- [ ] Linux version
- [ ] Menu bar temperature monitor
- [ ] SMART history and alerts
- [ ] Export reports (PDF / JSON)
- [ ] Localization
- [ ] Homebrew cask
- [ ] Signed and notarized builds

Ideas and votes welcome in [Issues](https://github.com/vladimorrr/TrueDrive/issues).

## Contributing

Bug reports, drive compatibility reports and pull requests are very welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) first. Reporting how TrueDrive works with **your** drive (model, enclosure, connection) is one of the most helpful things you can do — use the [drive report template](https://github.com/vladimorrr/TrueDrive/issues/new?template=drive_report.md).

Curious about the internals? See [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md).

## Privacy

TrueDrive collects nothing. It makes no network connections, has no analytics or crash reporting, and stores only your preferences locally. Serial numbers are hidden by default in the UI so you can share screenshots safely.

## License

Copyright © 2026 [vladimorrr](https://github.com/vladimorrr). Licensed under the [PolyForm Noncommercial License 1.0.0](LICENSE).

- ✅ Free to download, use, study, modify and share for **personal and non-commercial** purposes (individuals, schools, charities, public institutions).
- ❌ Selling TrueDrive, or using it or its code in a **paid product or service**, is not allowed without written permission.
- Want to use it commercially? Open an issue to ask.

## Acknowledgements

- The **NVM Express Base Specification** (SMART / Health Information log page) and the **ATA/ATAPI Command Set** (SMART attributes) from NVM Express, Inc. and the T13 committee.
- Inspired by **CrystalDiskInfo**, **H2testw** and **f3** — wonderful tools that showed what a drive utility should be. No code was taken from them; TrueDrive is an independent implementation.

<!--
Suggested GitHub topics:
macos, ssd, smart, nvme, sd-card, usb-flash-drive, fake-usb, disk-health, crystaldiskinfo-alternative, h2testw, f3, disk-benchmark, bad-sectors, swiftui, apple-silicon, storage, hard-drive, mac-app
-->
