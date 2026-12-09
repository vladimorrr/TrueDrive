# Changelog

All notable changes to TrueDrive are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.0] - 2026-12-08

First public release.

### Added

- **Health check (S.M.A.R.T.)**
  - Native NVMe SMART for internal Apple Silicon / Intel SSDs and Thunderbolt NVMe drives (no kernel extension, no admin password).
  - Native ATA SMART for SATA SSDs and hard drives.
  - Optional smartmontools fallback when `smartctl` is installed.
  - Health percentage and GOOD / CAUTION / BAD / UNKNOWN status with an explanation of the contributing factors.
  - Temperature with live history graph, power-on hours, power cycles, data read/written, unsafe shutdowns, media errors, available spare, percentage used, firmware, model and serial (hidden by default).
  - Full raw NVMe SMART log and ATA attribute tables.
- **Fake Check** (counterfeit capacity test)
  - Writes verifiable 4 KiB blocks to all free space with uncached I/O and verifies every byte.
  - Detects corrupted, aliased (wrap-around) and unreadable blocks; GENUINE / FAKE / DAMAGED verdict with estimated real capacity.
  - Resume verification or clean up leftover test files from interrupted runs.
  - Press-and-hold confirmation when the drive already contains data; keeps the Mac awake during tests.
- **Erase / Format** with exFAT, FAT32, APFS and Mac OS Extended, MBR or GUID, smart defaults, a two-step review and a 3-second hold.
- **Fix fake drive**: repartitions a counterfeit drive to its verified real capacity.
- **Safety**: the running macOS drive is always protected. Internal drives and drives containing Windows, Linux, macOS installs or Time Machine backups are protected by default. Drive identity is re-checked before every erase.
- **Write-protected detection** (worn-out flash drives, SD lock switch) and non-destructive **Repair Volume**.
- **New device popup**, right-click drive menu (Show in Finder, Copy Info, Eject, Erase, Fix), built-in settings panel, notifications when tests finish, °C/°F, keep window on top.
- **Live activity**, a **read-only speed test** for protected drives, USB link-speed detection, and best-speed results when a test is stopped early.
- **Health from tests** for drives without SMART (USB sticks, SD cards).
- About window with license, links and Copy Diagnostics; Save Report (Markdown) for any drive.
- Branded drag-to-Applications installer (DMG).
- **Speed test**
  - Sequential read/write (8 MiB blocks) and 4K random read/write (QD1, IOPS) with uncached I/O and incompressible data.
  - 256 MB / 1 GB / 4 GB test sizes and a live speed graph.
- **Surface scan**
  - Read-only full-device scan with a color map (good / slow / very slow / unreadable).
  - Adaptive slow-block detection and an LBA list of unreadable sectors.
  - Read-only raw access through Apple's `authopen` and the standard password prompt. Nothing runs as root.
- **App**
  - Full and Compact window modes, light/dark toggle, hot-plug drive detection.
  - Safety guards: write tests disabled on the macOS system drive, disk images and (by default) fixed internal drives.
- **CLI**: `truedrive-cli list` and `truedrive-cli health <disk>` (read-only).

[Unreleased]: https://github.com/vladimorrr/TrueDrive/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/vladimorrr/TrueDrive/releases/tag/v1.0.0
