// C declarations that Swift cannot express with a guaranteed memory layout.

#include <stdint.h>
#include <notify.h>
#include <libkern/OSThermalNotification.h>

// AppleSMC user-client parameter block (kSMCHandleYPCEvent, selector 2).
// The kernel expects exactly this 80-byte C layout, so it is declared in C
// rather than as a Swift struct whose layout is not guaranteed.
typedef struct {
    uint8_t major, minor, build, reserved;
    uint16_t release;
} SMCVersion;

typedef struct {
    uint16_t version, length;
    uint32_t cpuPLimit, gpuPLimit, memPLimit;
} SMCPLimitData;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t dataAttributes;
} SMCKeyInfoData;

typedef struct {
    uint32_t key;
    SMCVersion version;
    SMCPLimitData pLimitData;
    SMCKeyInfoData keyInfo;
    uint8_t result;
    uint8_t status;
    uint8_t data8;
    uint32_t data32;
    uint8_t bytes[32];
} SMCParam;
