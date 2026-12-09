// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
#include "CDriveKit.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/storage/ata/ATASMARTLib.h>
#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <sys/disk.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <unistd.h>

// Apple's NVMe SMART user client (NVMeSMARTLib.plugin). The type UUID is
// advertised by the controller itself in its "IOCFPlugInTypes" property.
#define DH_NVME_SMART_TYPE_ID CFUUIDGetConstantUUIDWithBytes(kCFAllocatorDefault, \
    0xAA, 0x0F, 0xA6, 0xF9, 0xC2, 0xD6, 0x45, 0x7F, 0xB1, 0x0B, 0x59, 0xA1, 0x32, 0x53, 0x29, 0x2F)
#define DH_NVME_SMART_INTERFACE_ID CFUUIDGetConstantUUIDWithBytes(kCFAllocatorDefault, \
    0xCC, 0xD1, 0xDB, 0x19, 0xFD, 0x9A, 0x4D, 0xAF, 0xBF, 0x95, 0x12, 0x45, 0x4B, 0x23, 0x0A, 0xB6)

// Only the first two entry points are used; their layout is stable across
// macOS releases (smartmontools relies on the same layout).
typedef struct DHNVMeSMARTInterface {
    IUNKNOWN_C_GUTS;
    UInt16 version;
    UInt16 revision;
    IOReturn (*SMARTReadData)(void *self, void *smartLog);
    IOReturn (*GetIdentifyData)(void *self, void *identify, unsigned int ns);
} DHNVMeSMARTInterface;

static int is_true(CFTypeRef v) {
    if (!v) return 0;
    int r = 0;
    if (CFGetTypeID(v) == CFBooleanGetTypeID()) r = CFBooleanGetValue((CFBooleanRef)v);
    CFRelease(v);
    return r;
}

// Walks up from the IOMedia for `bsdName` to the first ancestor whose boolean
// property `key` is true. Returns a retained service or 0.
static io_service_t find_capable_service(const char *bsdName, CFStringRef key) {
    if (!bsdName) return 0;
    CFMutableDictionaryRef match = IOBSDNameMatching(kIOMainPortDefault, 0, bsdName);
    if (!match) return 0;
    io_registry_entry_t cur = IOServiceGetMatchingService(kIOMainPortDefault, match); // consumes match
    for (int depth = 0; cur && depth < 32; depth++) {
        CFTypeRef v = IORegistryEntryCreateCFProperty(cur, key, kCFAllocatorDefault, 0);
        if (is_true(v)) return cur;
        io_registry_entry_t parent = 0;
        kern_return_t kr = IORegistryEntryGetParentEntry(cur, kIOServicePlane, &parent);
        IOObjectRelease(cur);
        cur = (kr == KERN_SUCCESS) ? parent : 0;
    }
    if (cur) IOObjectRelease(cur);
    return 0;
}

static io_service_t find_nvme_service(const char *bsdName) {
    return find_capable_service(bsdName, CFSTR("NVMe SMART Capable"));
}

int dh_nvme_capable(const char *bsdName) {
    io_service_t s = find_nvme_service(bsdName);
    if (!s) return 0;
    IOObjectRelease(s);
    return 1;
}

int dh_nvme_read(const char *bsdName, uint8_t *smartLog512, uint8_t *identify4096,
                 int *identifyOK, int32_t *ioReturn) {
    if (identifyOK) *identifyOK = 0;
    if (ioReturn) *ioReturn = 0;

    io_service_t svc = find_nvme_service(bsdName);
    if (!svc) return DH_ERR_NOT_NVME;

    IOCFPlugInInterface **plugin = NULL;
    SInt32 score = 0;
    kern_return_t kr = IOCreatePlugInInterfaceForService(svc, DH_NVME_SMART_TYPE_ID,
                                                         kIOCFPlugInInterfaceID, &plugin, &score);
    IOObjectRelease(svc);
    if (kr != KERN_SUCCESS || !plugin) {
        if (ioReturn) *ioReturn = kr;
        return DH_ERR_PLUGIN;
    }

    DHNVMeSMARTInterface **smart = NULL;
    HRESULT hr = (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(DH_NVME_SMART_INTERFACE_ID),
                                           (LPVOID *)&smart);
    if (hr != S_OK || !smart) {
        IODestroyPlugInInterface(plugin);
        return DH_ERR_INTERFACE;
    }

    int rc = DH_OK;
    memset(smartLog512, 0, 512);
    IOReturn r = (*smart)->SMARTReadData(smart, smartLog512);
    if (r != kIOReturnSuccess) {
        if (ioReturn) *ioReturn = r;
        rc = DH_ERR_READ;
    } else if (identify4096) {
        memset(identify4096, 0, 4096);
        if ((*smart)->GetIdentifyData(smart, identify4096, 0) == kIOReturnSuccess && identifyOK)
            *identifyOK = 1;
    }

    (*smart)->Release(smart);
    IODestroyPlugInInterface(plugin);
    return rc;
}

int dh_ata_capable(const char *bsdName) {
    io_service_t s = find_capable_service(bsdName, CFSTR("SMART Capable"));
    if (!s) return 0;
    IOObjectRelease(s);
    return 1;
}

int dh_ata_read(const char *bsdName, uint8_t *data512, uint8_t *thresholds512,
                int *thresholdsOK, int *exceeded, int32_t *ioReturn) {
    if (thresholdsOK) *thresholdsOK = 0;
    if (exceeded) *exceeded = 0;
    if (ioReturn) *ioReturn = 0;

    io_service_t svc = find_capable_service(bsdName, CFSTR("SMART Capable"));
    if (!svc) return DH_ERR_NOT_NVME;

    IOCFPlugInInterface **plugin = NULL;
    SInt32 score = 0;
    kern_return_t kr = IOCreatePlugInInterfaceForService(svc, kIOATASMARTUserClientTypeID,
                                                         kIOCFPlugInInterfaceID, &plugin, &score);
    IOObjectRelease(svc);
    if (kr != KERN_SUCCESS || !plugin) {
        if (ioReturn) *ioReturn = kr;
        return DH_ERR_PLUGIN;
    }
    IOATASMARTInterface **smart = NULL;
    HRESULT hr = (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIOATASMARTInterfaceID), (LPVOID *)&smart);
    if (hr != S_OK || !smart) {
        IODestroyPlugInInterface(plugin);
        return DH_ERR_INTERFACE;
    }

    int rc = DH_OK;
    Boolean ex = false;
    if ((*smart)->SMARTReturnStatus(smart, &ex) == kIOReturnSuccess && exceeded) *exceeded = ex ? 1 : 0;

    ATASMARTData data;
    memset(&data, 0, sizeof data);
    IOReturn r = (*smart)->SMARTReadData(smart, &data);
    if (r != kIOReturnSuccess) {
        if (ioReturn) *ioReturn = r;
        rc = DH_ERR_READ;
    } else {
        memcpy(data512, &data, 512);
        ATASMARTDataThresholds th;
        memset(&th, 0, sizeof th);
        if (thresholds512 && (*smart)->SMARTReadDataThresholds(smart, &th) == kIOReturnSuccess) {
            memcpy(thresholds512, &th, 512);
            if (thresholdsOK) *thresholdsOK = 1;
        }
    }
    (*smart)->Release(smart);
    IODestroyPlugInInterface(plugin);
    return rc;
}

int dh_disk_geometry(int fd, uint32_t *blockSize, uint64_t *blockCount) {
    if (ioctl(fd, DKIOCGETBLOCKSIZE, blockSize) != 0) return -1;
    if (ioctl(fd, DKIOCGETBLOCKCOUNT, blockCount) != 0) return -1;
    return 0;
}

int dh_set_nocache(int fd, int on) { return fcntl(fd, F_NOCACHE, on ? 1 : 0); }

int dh_full_fsync(int fd) {
    if (fcntl(fd, F_FULLFSYNC) == 0) return 0;
    return fsync(fd); // some filesystems (e.g. network) don't support F_FULLFSYNC
}

int dh_recv_fd(int sock) {
    char data[256];
    struct iovec iov = { data, sizeof data };
    union { struct cmsghdr hdr; char buf[CMSG_SPACE(sizeof(int))]; } ctl;
    struct msghdr msg;
    memset(&msg, 0, sizeof msg);
    msg.msg_iov = &iov;
    msg.msg_iovlen = 1;
    msg.msg_control = ctl.buf;
    msg.msg_controllen = sizeof ctl.buf;
    ssize_t n;
    do { n = recvmsg(sock, &msg, 0); } while (n < 0 && errno == EINTR);
    if (n <= 0) return -1;
    for (struct cmsghdr *c = CMSG_FIRSTHDR(&msg); c; c = CMSG_NXTHDR(&msg, c)) {
        if (c->cmsg_level == SOL_SOCKET && c->cmsg_type == SCM_RIGHTS) {
            int fd;
            memcpy(&fd, CMSG_DATA(c), sizeof fd);
            return fd;
        }
    }
    return -1;
}
