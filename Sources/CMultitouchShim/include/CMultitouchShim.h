#ifndef CMULTITOUCH_SHIM_H
#define CMULTITOUCH_SHIM_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uint64_t deviceID;
    int32_t familyID;
    bool isBuiltIn;
} MTDeviceSummary;

typedef void (*MTTouchFrameHandler)(
    double x,
    double y,
    int32_t state,
    double timestamp,
    int32_t fingerCount,
    void * _Nullable context
);

/// Attempts to dlopen MultitouchSupport.framework and resolve required symbols.
bool mt_shim_load(void);

/// Lists currently available multitouch devices. Returns number of entries written (up to maxCount).
int32_t mt_shim_list_devices(MTDeviceSummary * _Nonnull outList, int32_t maxCount);

/// Starts streaming touch frames from the external (non-built-in) multitouch device matching targetDeviceID.
/// If targetDeviceID == 0, attaches only to non-built-in devices matching a known Siri Remote family ID.
/// Returns true if at least one device was started.
bool mt_shim_start(uint64_t targetDeviceID, MTTouchFrameHandler _Nonnull handler, void * _Nullable context);

/// Stops streaming and unregisters callbacks from any attached devices.
void mt_shim_stop(void);

#ifdef __cplusplus
}
#endif

#endif /* CMULTITOUCH_SHIM_H */
