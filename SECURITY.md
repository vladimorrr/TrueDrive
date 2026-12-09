# Security Policy

TrueDrive talks to storage hardware and, for Surface Scan, asks macOS for read-only raw disk access. We take reports about data safety and privilege handling seriously.

## Supported versions

| Version | Supported |
|---|:---:|
| Latest release | ✅ |
| Older releases | ❌ |

Security fixes are released as a new version; please update to the latest release.

## Reporting a vulnerability

**Please do not open a public issue for security problems.**

Report privately through GitHub Security Advisories:

1. Go to the repository's **Security** tab → **Advisories** → **Report a vulnerability**
   (direct link: https://github.com/vladimorrr/TrueDrive/security/advisories/new).
2. Describe the issue, the affected version, your macOS version and Mac model, and steps to reproduce.
3. If the issue involves data loss, include the drive type and file system, and whether the data was on the tested volume.

What to expect:

- Acknowledgement within a few days.
- An assessment and, where confirmed, a fix and a coordinated disclosure through a published advisory. Reporters are credited unless they prefer otherwise.

Examples of what we consider security or safety issues:

- Any path where TrueDrive writes to, modifies, or deletes data it did not create (outside its own test files).
- Fake Check or Speed test running on a volume where they should be disabled (system drive, disk images, fixed internal drives by default).
- Raw device access being obtained with more than read-only rights, or the descriptor leaking to other processes.
- Any network access or data leaving the Mac.

## What this app does with your drives

| Feature | Access | Writes? |
|---|---|---|
| Health check | Reads SMART data via IOKit (NVMe / ATA) or, if installed, `smartctl`. | No |
| Surface scan | Gets a **read-only** descriptor for the raw device (`/dev/rdiskN`) from Apple's `authopen` after the standard macOS password prompt. | No |
| Fake Check | Creates test files in a `TrueDrive-FakeCheck.noindex` folder in **free space** on the chosen volume, verifies them, deletes them. | Only its own temporary files |
| Speed test | Creates one temporary test file in free space, deletes it afterwards. | Only its own temporary file |

| Erase / Format, Fix fake drive | Runs Apple's `diskutil eraseDisk` / `partitionDisk` on the selected drive after two confirmation steps and a 3-second hold. | Yes: erases the selected drive |
| Repair Volume | Runs `diskutil repairVolume` (First Aid). | Repairs file system structures only |

- **The drive running macOS is always protected**: no write test, erase or repair can target it, and no setting changes that.
- Also protected by default (each can be turned off in Settings › Safety with a 3-second hold): fixed internal drives, and drives that contain Windows, Linux, a macOS installation or a Time Machine backup. Disk images and write-protected media are never written to.
- Immediately before erasing, TrueDrive re-reads the drive list and verifies the same physical drive (model, serial, size) is still at that disk number and is still allowed. Otherwise nothing happens.
- Fake Check and Speed test never modify existing files.
- On a **counterfeit** drive, the hardware itself may overwrite existing data when Fake Check writes past the drive's real capacity. TrueDrive warns before testing a drive that contains data and requires an explicit press-and-hold confirmation. Back up first, or test empty drives.
- Nothing in TrueDrive runs as root. Raw access is a read-only file descriptor handed over by Apple's `authopen` and closed when the scan ends.
- **No network access, no telemetry, no accounts.** TrueDrive never sees or stores your password — the macOS system prompt handles it.
