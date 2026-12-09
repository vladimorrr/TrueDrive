// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
// CDriveKit — tiny C shim for the few macOS APIs Swift cannot call directly.
// All functions here are read-only with respect to the drive, except the
// fcntl helpers which only change caching behaviour of an open file descriptor.
#ifndef CDRIVEKIT_H
#define CDRIVEKIT_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Result codes for dh_nvme_read.
enum {
    DH_OK = 0,
    DH_ERR_NO_MEDIA = 1,      // BSD name not found
    DH_ERR_NOT_NVME = 2,      // no "NVMe SMART Capable" ancestor
    DH_ERR_PLUGIN = 3,        // IOCreatePlugInInterfaceForService failed
    DH_ERR_INTERFACE = 4,     // QueryInterface failed
    DH_ERR_READ = 5           // SMARTReadData failed
};

/// Returns 1 if the whole-disk BSD name (e.g. "disk0") sits on an NVMe
/// controller that exposes Apple's NVMe SMART user client, 0 otherwise.
int dh_nvme_capable(const char *bsdName);

/// Reads the NVMe SMART / Health Information log page (512 bytes) and,
/// when possible, the Identify Controller data (4096 bytes).
/// `identifyOK` is set to 1 when `identify4096` was filled.
/// `ioReturn` receives the raw IOReturn of the failing call (for diagnostics).
int dh_nvme_read(const char *bsdName,
                 uint8_t *smartLog512,
                 uint8_t *identify4096,
                 int *identifyOK,
                 int32_t *ioReturn);

/// Returns 1 if the disk sits on a SATA/ATA device that exposes Apple's
/// public ATA SMART interface ("SMART Capable"), 0 otherwise.
int dh_ata_capable(const char *bsdName);

/// Reads ATA SMART data (512 bytes) and thresholds (512 bytes) and the
/// overall SMART verdict (`exceeded` = 1 when the drive predicts failure).
/// Read-only: no self-tests are started and no settings are changed.
int dh_ata_read(const char *bsdName, uint8_t *data512, uint8_t *thresholds512,
                int *thresholdsOK, int *exceeded, int32_t *ioReturn);

/// Receives a file descriptor sent with SCM_RIGHTS on a UNIX socket
/// (used with /usr/libexec/authopen -stdoutpipe). Returns -1 on failure/EOF.
int dh_recv_fd(int sock);

/// Logical block size and count of an open raw/block device.
int dh_disk_geometry(int fd, uint32_t *blockSize, uint64_t *blockCount);

/// Turns the unified buffer cache off (1) or on (0) for fd.
int dh_set_nocache(int fd, int on);

/// Flushes the drive's own write cache to permanent storage (F_FULLFSYNC).
int dh_full_fsync(int fd);

#ifdef __cplusplus
}
#endif

#endif
