// The headphones: a second output beside the speaker's, on any device and any pair of its channels. The two devices have a
// clock each, so it reads a hair faster or slower than it is written, and never runs dry or over. See dj.h.
#include "dj.h"
#include <AudioToolbox/AudioToolbox.h>
#include <CoreAudio/CoreAudio.h>
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#define ROOM 16384u
#define BEST 2600.0 // frames that lie here at best: 59 ms

static struct {
    float ring[ROOM][2];
    _Atomic uint64_t in, out;
    _Atomic bool on;
    double at;     // between `out` and the next frame
    double slow;   // the filling, smoothed
    bool filling;
    AudioUnit unit;
} p;

bool dj_phones_on(void) REALTIME { return atomic_load_explicit(&p.on, memory_order_relaxed); }

void dj_phones_write(const float *x, uint32_t n) REALTIME {
    uint64_t in = atomic_load_explicit(&p.in, memory_order_relaxed), out = atomic_load_explicit(&p.out, memory_order_acquire);
    if (in - out + n > ROOM) return;
    for (uint32_t i = 0; i < n; i++, in++) memcpy(p.ring[in % ROOM], x + 2 * i, 8);
    atomic_store_explicit(&p.in, in, memory_order_release);
}

uint32_t dj_phones_pull(float *o, uint32_t n) REALTIME {
    uint64_t in = atomic_load_explicit(&p.in, memory_order_acquire), out = atomic_load_explicit(&p.out, memory_order_relaxed);
    memset(o, 0, (size_t)n * 8);
    double have = (double)(in - out);
    if (p.filling) { if (have < BEST) return 0; p.filling = false; p.slow = have; p.at = 0; }
    p.slow += (have - p.slow) * 0.02;
    double rate = 1 + (p.slow - BEST) * 2e-6;
    rate = rate > 1.004 ? 1.004 : rate < 0.996 ? 0.996 : rate;
    uint32_t i = 0;
    for (; i < n; i++) {
        if (in - out < 3) { p.filling = true; break; }
        const float *a = p.ring[out % ROOM], *b = p.ring[(out + 1) % ROOM];
        float f = (float)p.at;
        o[2 * i] = a[0] + (b[0] - a[0]) * f; o[2 * i + 1] = a[1] + (b[1] - a[1]) * f;
        p.at += rate;
        while (p.at >= 1) { p.at -= 1; out++; }
    }
    atomic_store_explicit(&p.out, out, memory_order_release);
    return i;
}

static OSStatus callback(void *c, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *t, UInt32 bus, UInt32 n, AudioBufferList *list) REALTIME {
    (void)c; (void)t; (void)bus; (void)flags;
    dj_phones_pull(list->mBuffers[0].mData, n);
    return noErr;
}

static uint32_t channels(AudioDeviceID d) {
    AudioObjectPropertyAddress a = {kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeOutput, 0};
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(d, &a, 0, NULL, &size) || !size) return 0;
    AudioBufferList *l = malloc(size);
    uint32_t n = 0;
    if (l && !AudioObjectGetPropertyData(d, &a, 0, NULL, &size, l)) for (UInt32 i = 0; i < l->mNumberBuffers; i++) n += l->mBuffers[i].mNumberChannels;
    free(l);
    return n;
}

static bool text(AudioDeviceID d, AudioObjectPropertySelector what, char *out, size_t size) {
    AudioObjectPropertyAddress a = {what, kAudioObjectPropertyScopeGlobal, 0};
    CFStringRef s = NULL; UInt32 n = sizeof s;
    if (AudioObjectGetPropertyData(d, &a, 0, NULL, &n, &s) || !s) return false;
    bool ok = CFStringGetCString(s, out, (CFIndex)size, kCFStringEncodingUTF8);
    CFRelease(s);
    for (char *c = out; ok && *c; c++) if (*c == '\t' || *c == '\n') *c = ' ';
    return ok;
}

static uint32_t devices(AudioDeviceID *out, uint32_t most) {
    AudioObjectPropertyAddress a = {kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal, 0};
    UInt32 size = most * sizeof *out;
    return AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, 0, NULL, &size, out) ? 0 : size / sizeof *out;
}

int32_t dj_outputs(uint8_t *out, size_t bytes) {
    AudioDeviceID all[64];
    size_t at = 0;
    for (uint32_t i = 0, n = devices(all, 64); i < n; i++) {
        uint32_t c = channels(all[i]);
        char uid[256], name[256];
        if (!c || !text(all[i], kAudioDevicePropertyDeviceUID, uid, sizeof uid) || !text(all[i], kAudioObjectPropertyName, name, sizeof name)) continue;
        for (uint32_t k = 0; k + 1 < (c < 2 ? 2 : c) && k < 8; k += 2) {
            char line[600];
            int m = c > 2 ? snprintf(line, sizeof line, "%s\t%u\t%s, %u and %u\n", uid, k, name, k + 1, k + 2) : snprintf(line, sizeof line, "%s\t0\t%s\n", uid, name);
            if (m < 0 || at + (size_t)m > bytes) return (int32_t)at;
            memcpy(out + at, line, (size_t)m); at += (size_t)m;
        }
    }
    return (int32_t)at;
}

void dj_phones_close(void) {
    atomic_store(&p.on, false);
    if (!p.unit) return;
    AudioOutputUnitStop(p.unit); AudioUnitUninitialize(p.unit); AudioComponentInstanceDispose(p.unit);
    p.unit = NULL;
}

int32_t dj_phones_open(const uint8_t *uid, size_t bytes, int32_t first) {
    dj_phones_close();
    AudioDeviceID all[64], d = 0;
    for (uint32_t i = 0, n = devices(all, 64); i < n && !d; i++) {
        char u[256];
        if (text(all[i], kAudioDevicePropertyDeviceUID, u, sizeof u) && strlen(u) == bytes && !memcmp(u, uid, bytes)) d = all[i];
    }
    if (!d) return -1;
    uint32_t have = channels(d);
    if (first < 0 || (uint32_t)first >= (have ? have : 1)) return -2;
    AudioComponentDescription what = {kAudioUnitType_Output, kAudioUnitSubType_HALOutput, kAudioUnitManufacturer_Apple, 0, 0};
    AudioComponent c = AudioComponentFindNext(NULL, &what);
    OSStatus e = c ? AudioComponentInstanceNew(c, &p.unit) : -3;
    AudioStreamBasicDescription ours = {.mSampleRate = DJ_RATE, .mFormatID = kAudioFormatLinearPCM, .mFormatFlags = kAudioFormatFlagsNativeFloatPacked,
        .mBytesPerPacket = 8, .mFramesPerPacket = 1, .mBytesPerFrame = 8, .mChannelsPerFrame = 2, .mBitsPerChannel = 32};
    AURenderCallbackStruct call = {callback, NULL};
    if (!e) e = AudioUnitSetProperty(p.unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &d, sizeof d);
    if (!e) e = AudioUnitSetProperty(p.unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &ours, sizeof ours);
    if (!e && have > 2) {
        SInt32 map[64];
        uint32_t n = have < 64 ? have : 64;
        for (uint32_t i = 0; i < n; i++) map[i] = (int32_t)i == first ? 0 : (int32_t)i == first + 1 ? 1 : -1;
        e = AudioUnitSetProperty(p.unit, kAudioOutputUnitProperty_ChannelMap, kAudioUnitScope_Output, 0, map, n * sizeof *map);
    }
    if (!e) e = AudioUnitSetProperty(p.unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &call, sizeof call);
    if (!e) e = AudioUnitInitialize(p.unit);
    atomic_store(&p.in, 0); atomic_store(&p.out, 0);
    p.filling = true; p.at = 0; p.slow = BEST;
    if (!e) e = AudioOutputUnitStart(p.unit);
    if (e) { dj_phones_close(); return e; }
    atomic_store(&p.on, true);
    return 0;
}
