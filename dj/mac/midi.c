// The way to and from DJ controllers: Core MIDI's messages with the time they were sent, in the order they came, from every
// controller that is plugged in, also later. What they mean is midi.blood's business. See dj.h.
#include "dj.h"
#include <CoreMIDI/CoreMIDI.h>
#include <dispatch/dispatch.h>
#include <mach/mach_time.h>
#include <os/lock.h>
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>

#define QUEUE 4096

static struct {
    os_unfair_lock lock;
    MIDIClientRef client; MIDIPortRef in, out;
    MIDIEndpointRef from[32], to[32]; int froms, tos;
    char names[1024];
    _Atomic uint64_t changes;
    struct { uint64_t at; uint32_t what; } queue[QUEUE];
    uint32_t put, got;
    dispatch_semaphore_t bell;
} m = {.lock = OS_UNFAIR_LOCK_INIT};

static mach_timebase_info_data_t base;

static dispatch_semaphore_t bell(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ m.bell = dispatch_semaphore_create(0); });
    return m.bell;
}
bool dj_wait(uint64_t ns) { return dispatch_semaphore_wait(bell(), dispatch_time(DISPATCH_TIME_NOW, (int64_t)ns)) == 0; }
void dj_wake(void) { dispatch_semaphore_signal(bell()); }

static void look_around(void) {
    os_unfair_lock_lock(&m.lock);
    size_t at = 0; int froms = 0;
    MIDIEndpointRef from[32];
    for (ItemCount i = 0, n = MIDIGetNumberOfSources(); i < n && froms < 32; i++) {
        MIDIEndpointRef e = MIDIGetSource(i);
        bool had = false;
        for (int k = 0; k < m.froms; k++) had |= m.from[k] == e;
        if (!had) MIDIPortConnectSource(m.in, e, NULL);
        CFStringRef s = NULL; char name[128];
        if (!MIDIObjectGetStringProperty(e, kMIDIPropertyDisplayName, &s) && s) {
            if (CFStringGetCString(s, name, sizeof name, kCFStringEncodingUTF8)) {
                int w = snprintf(m.names + at, sizeof m.names - at, "%s\n", name);
                if (w > 0 && at + (size_t)w < sizeof m.names) at += (size_t)w;
            }
            CFRelease(s);
        }
        from[froms++] = e;
    }
    m.names[at] = 0;
    memcpy(m.from, from, sizeof from); m.froms = froms;
    m.tos = 0;
    for (ItemCount i = 0; i < MIDIGetNumberOfDestinations() && m.tos < 32; i++) m.to[m.tos++] = MIDIGetDestination(i);
    os_unfair_lock_unlock(&m.lock);
    atomic_fetch_add(&m.changes, 1);
    dj_wake();
}

static void heard(uint32_t what, uint64_t at) {
    uint32_t kind = what >> 20 & 15;
    if (kind != 8 && kind != 9 && kind != 11) return;
    os_unfair_lock_lock(&m.lock);
    if (m.put - m.got < QUEUE) { m.queue[m.put % QUEUE].at = at; m.queue[m.put % QUEUE].what = what; m.put++; }
    os_unfair_lock_unlock(&m.lock);
    dj_wake();
}

int32_t dj_midi_open(void) {
    if (m.client) return 0;
    mach_timebase_info(&base);
    OSStatus e = MIDIClientCreateWithBlock(CFSTR("Opus Play"), &m.client, ^(const MIDINotification *x) { if (x->messageID == kMIDIMsgSetupChanged) look_around(); });
    if (!e) e = MIDIOutputPortCreate(m.client, CFSTR("Lamps"), &m.out);
    if (!e) e = MIDIInputPortCreateWithProtocol(m.client, CFSTR("Hands"), kMIDIProtocol_1_0, &m.in, ^(const MIDIEventList *l, void *c) {
        (void)c;
        const MIDIEventPacket *p = &l->packet[0];
        for (UInt32 i = 0; i < l->numPackets; i++, p = MIDIEventPacketNext(p)) {
            uint64_t t = p->timeStamp ? p->timeStamp : mach_absolute_time();
            for (UInt32 k = 0; k < p->wordCount; k++) {
                uint32_t w = p->words[k], type = w >> 28;
                if (type == 2) heard(w & 0xFFFFFF, (uint64_t)((__uint128_t)t * base.numer / base.denom));
                else if (type == 3 || type == 4) k += 1;
                else if (type == 5) k += 3;
            }
        }
    });
    if (e) { dj_midi_close(); return e; }
    look_around();
    return 0;
}

void dj_midi_close(void) {
    MIDIClientRef c = m.client;
    m.client = 0;
    if (c) MIDIClientDispose(c); // and its ports
    os_unfair_lock_lock(&m.lock);
    m.in = m.out = 0; m.froms = m.tos = 0; m.names[0] = 0; m.put = m.got = 0;
    os_unfair_lock_unlock(&m.lock);
}

int32_t dj_midi_names(uint8_t *out, size_t bytes) {
    os_unfair_lock_lock(&m.lock);
    size_t n = strlen(m.names);
    if (n > bytes) n = bytes;
    memcpy(out, m.names, n);
    os_unfair_lock_unlock(&m.lock);
    return (int32_t)n;
}

uint64_t dj_midi_changes(void) { return atomic_load(&m.changes); }

uint32_t dj_midi_next(uint64_t *at) {
    os_unfair_lock_lock(&m.lock);
    uint32_t what = 0;
    if (m.put != m.got) { *at = m.queue[m.got % QUEUE].at; what = m.queue[m.got % QUEUE].what; m.got++; }
    os_unfair_lock_unlock(&m.lock);
    return what;
}

void dj_midi_send(int32_t status, int32_t number, int32_t value) {
    if (!m.out) return;
    uint8_t b[3] = {(uint8_t)status, number & 127, value & 127};
    MIDIPacketList l;
    MIDIPacket *p = MIDIPacketListAdd(&l, sizeof l, MIDIPacketListInit(&l), 0, 3, b);
    os_unfair_lock_lock(&m.lock);
    MIDIEndpointRef to[32]; int n = m.tos;
    memcpy(to, m.to, sizeof to);
    os_unfair_lock_unlock(&m.lock);
    if (p) for (int i = 0; i < n; i++) MIDISend(m.out, to[i], &l);
}
