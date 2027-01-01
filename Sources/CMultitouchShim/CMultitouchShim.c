#include "CMultitouchShim.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>
#include <stdlib.h>

typedef struct {
    float x;
    float y;
} MTPoint;

typedef struct {
    MTPoint position;
    MTPoint velocity;
} MTVector;

typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;
    int32_t fingerID;
    int32_t handID;
    MTVector normalized;
    float size;
    int32_t zero1;
    float angle;
    float majorAxis;
    float minorAxis;
    MTVector absolute;
    int32_t zero2[2];
    float density;
} MTTouch;

typedef void *MTDeviceRef;
typedef int (*MTContactCallbackFunction)(MTDeviceRef device, MTTouch *data, int nFingers, double timestamp, int frame);

typedef CFArrayRef (*MTDeviceCreateListFn)(void);
typedef bool (*MTDeviceIsBuiltInFn)(MTDeviceRef);
typedef int (*MTDeviceGetFamilyIDFn)(MTDeviceRef, int *);
typedef int (*MTDeviceGetDeviceIDFn)(MTDeviceRef, uint64_t *);
typedef void (*MTDeviceStartFn)(MTDeviceRef, int);
typedef void (*MTDeviceStopFn)(MTDeviceRef);
typedef void (*MTRegisterContactFrameCallbackFn)(MTDeviceRef, MTContactCallbackFunction);
typedef void (*MTUnregisterContactFrameCallbackFn)(MTDeviceRef, MTContactCallbackFunction);

static void *g_framework = NULL;
static MTDeviceCreateListFn g_createList = NULL;
static MTDeviceIsBuiltInFn g_isBuiltIn = NULL;
static MTDeviceGetFamilyIDFn g_getFamilyID = NULL;
static MTDeviceGetDeviceIDFn g_getDeviceID = NULL;
static MTDeviceStartFn g_start = NULL;
static MTDeviceStopFn g_stop = NULL;
static MTRegisterContactFrameCallbackFn g_registerCB = NULL;
static MTUnregisterContactFrameCallbackFn g_unregisterCB = NULL;

static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static MTTouchFrameHandler g_handler = NULL;
static void *g_context = NULL;
static MTDeviceRef g_activeDevices[8];
static int32_t g_activeCount = 0;

bool mt_shim_load(void) {
    pthread_mutex_lock(&g_lock);
    if (g_framework != NULL) {
        pthread_mutex_unlock(&g_lock);
        return true;
    }

    const char *path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport";
    void *handle = dlopen(path, RTLD_LAZY);
    if (!handle) {
        pthread_mutex_unlock(&g_lock);
        return false;
    }

    g_createList = (MTDeviceCreateListFn)dlsym(handle, "MTDeviceCreateList");
    g_isBuiltIn = (MTDeviceIsBuiltInFn)dlsym(handle, "MTDeviceIsBuiltIn");
    g_getFamilyID = (MTDeviceGetFamilyIDFn)dlsym(handle, "MTDeviceGetFamilyID");
    g_getDeviceID = (MTDeviceGetDeviceIDFn)dlsym(handle, "MTDeviceGetDeviceID");
    g_start = (MTDeviceStartFn)dlsym(handle, "MTDeviceStart");
    g_stop = (MTDeviceStopFn)dlsym(handle, "MTDeviceStop");
    g_registerCB = (MTRegisterContactFrameCallbackFn)dlsym(handle, "MTRegisterContactFrameCallback");
    g_unregisterCB = (MTUnregisterContactFrameCallbackFn)dlsym(handle, "MTUnregisterContactFrameCallback");

    if (!g_createList || !g_start || !g_stop || !g_registerCB || !g_unregisterCB) {
        dlclose(handle);
        pthread_mutex_unlock(&g_lock);
        return false;
    }

    g_framework = handle;
    pthread_mutex_unlock(&g_lock);
    return true;
}

static int internal_contact_callback(MTDeviceRef device, MTTouch *data, int nFingers, double timestamp, int frame) {
    (void)device;
    (void)frame;

    pthread_mutex_lock(&g_lock);
    MTTouchFrameHandler handler = g_handler;
    void *context = g_context;
    pthread_mutex_unlock(&g_lock);

    if (!handler) {
        return 0;
    }

    if (nFingers <= 0 || data == NULL) {
        handler(0.0, 0.0, 7, timestamp, 0, context);
        return 0;
    }

    // Report primary finger contact
    MTTouch primary = data[0];
    handler(
        (double)primary.normalized.position.x,
        (double)primary.normalized.position.y,
        primary.state,
        timestamp,
        (int32_t)nFingers,
        context
    );
    return 0;
}

static bool is_known_siri_remote_family(int32_t familyID) {
    // Apple TV Siri Remote multitouch family IDs (explicitly excluding Magic Trackpad 128/129/131).
    // 161 was measured on Mac mini (macOS 27.3.1) for the 1st-gen A1962 (PID 0x026D):
    // surface 3460x3640.
    // 145 was measured on Mac mini (macOS 27.3.1) for the 3rd-gen A2854 (PID 0x0315):
    // surface 2775x2775, circular sensor. The 4th-gen Siri Remote (PID 0x0316) has the
    // same familyID 145 and surface 2775x2775 (measured on Mac mini 2026-12-29).
    return familyID == 102 || familyID == 103 || familyID == 130 || familyID == 145 || familyID == 161;
}

static bool is_magic_trackpad_family(int32_t familyID) {
    return familyID == 128 || familyID == 129 || familyID == 131;
}

int32_t mt_shim_list_devices(MTDeviceSummary *outList, int32_t maxCount) {
    if (!outList || maxCount <= 0) {
        return 0;
    }
    if (!mt_shim_load()) {
        return 0;
    }

    CFArrayRef list = g_createList();
    if (!list) {
        return 0;
    }

    CFIndex count = CFArrayGetCount(list);
    int32_t written = 0;
    for (CFIndex i = 0; i < count && written < maxCount; i++) {
        MTDeviceRef dev = (MTDeviceRef)CFArrayGetValueAtIndex(list, i);
        if (!dev) continue;

        uint64_t devID = 0;
        int familyID = 0;
        bool builtIn = false;

        if (g_getDeviceID) g_getDeviceID(dev, &devID);
        if (g_getFamilyID) g_getFamilyID(dev, &familyID);
        if (g_isBuiltIn) builtIn = g_isBuiltIn(dev);

        outList[written].deviceID = devID;
        outList[written].familyID = (int32_t)familyID;
        outList[written].isBuiltIn = builtIn;
        written++;
    }

    CFRelease(list);
    return written;
}

void mt_shim_stop(void) {
    pthread_mutex_lock(&g_lock);
    for (int32_t i = 0; i < g_activeCount; i++) {
        MTDeviceRef dev = g_activeDevices[i];
        if (dev) {
            if (g_unregisterCB) g_unregisterCB(dev, internal_contact_callback);
            if (g_stop) g_stop(dev);
            CFRelease(dev);
            g_activeDevices[i] = NULL;
        }
    }
    g_activeCount = 0;
    g_handler = NULL;
    g_context = NULL;
    pthread_mutex_unlock(&g_lock);
}

bool mt_shim_start(uint64_t targetDeviceID, MTTouchFrameHandler handler, void *context) {
    if (!handler || !mt_shim_load()) {
        return false;
    }

    mt_shim_stop();

    CFArrayRef list = g_createList();
    if (!list) {
        return false;
    }

    pthread_mutex_lock(&g_lock);
    g_handler = handler;
    g_context = context;

    CFIndex count = CFArrayGetCount(list);
    for (CFIndex i = 0; i < count && g_activeCount < 8; i++) {
        MTDeviceRef dev = (MTDeviceRef)CFArrayGetValueAtIndex(list, i);
        if (!dev) continue;

        bool builtIn = g_isBuiltIn ? g_isBuiltIn(dev) : false;
        if (builtIn) continue;

        uint64_t devID = 0;
        int familyID = 0;
        if (g_getDeviceID) g_getDeviceID(dev, &devID);
        if (g_getFamilyID) g_getFamilyID(dev, &familyID);

        bool matched = false;
        if (is_magic_trackpad_family((int32_t)familyID)) {
            matched = false;
        } else if (targetDeviceID != 0 && devID == targetDeviceID) {
            matched = true;
        } else {
            // The remote's HID interfaces do not expose "Multitouch ID", so the
            // caller usually passes 0 (or a LocationID); fall back to family ID.
            matched = is_known_siri_remote_family((int32_t)familyID);
        }

        if (matched) {
            CFRetain(dev);
            g_registerCB(dev, internal_contact_callback);
            g_start(dev, 0);
            g_activeDevices[g_activeCount++] = dev;
        }
    }

    bool started = (g_activeCount > 0);
    if (!started) {
        g_handler = NULL;
        g_context = NULL;
    }
    pthread_mutex_unlock(&g_lock);

    CFRelease(list);
    return started;
}
