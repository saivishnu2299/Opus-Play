// memset_s
#define __STDC_WANT_LIB_EXT1__ 1
// Lends the samples that go to a speaker to somebody else, who takes them as they come: the DJ's decks. As long as it is on,
// `sm_speaker_write` puts them here, and no speaker sounds of them. Beside them lies what they are: whose, and from which
// place of the song on. See `lend/lend.blood`.
#include "sound_mac.h"
#include <os/lock.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#define ROOM (8u * 44100) // frames
#define NOTES 256

static struct {
    _Atomic bool on;
    os_unfair_lock lock;
    float *ring;
    uint64_t in, out;
    struct { uint64_t before; struct sm_note note; } notes[NOTES]; // `before` which frame it was put
    uint32_t put, got;
} l = {.lock = OS_UNFAIR_LOCK_INIT};

bool sm_lent(void) { return atomic_load_explicit(&l.on, memory_order_acquire); }

void sm_lend(bool on) {
    os_unfair_lock_lock(&l.lock);
    if (on && !l.ring) l.ring = malloc(ROOM * 8);
    if (!on && l.ring) { memset_s(l.ring, ROOM * 8, 0, ROOM * 8); free(l.ring); l.ring = NULL; }
    l.in = l.out = 0; l.put = l.got = 0;
    atomic_store(&l.on, on && l.ring);
    os_unfair_lock_unlock(&l.lock);
}

uint64_t sm_lend_write(const float *x, uint64_t n, uint64_t most) {
    os_unfair_lock_lock(&l.lock);
    if (!l.ring) { os_unfair_lock_unlock(&l.lock); return n; }
    uint64_t have = l.in - l.out;
    if (most > ROOM) most = ROOM;
    if (have + n > most) n = have < most ? most - have : 0;
    for (uint64_t i = 0; i < n; i++, l.in++) memcpy(l.ring + 2 * (l.in % ROOM), x + 2 * i, 8);
    os_unfair_lock_unlock(&l.lock);
    return n;
}

void sm_lend_note(uint64_t ticket, uint64_t frame, int32_t what) {
    os_unfair_lock_lock(&l.lock);
    if (l.ring && l.put - l.got < NOTES) {
        l.notes[l.put % NOTES].before = l.in;
        l.notes[l.put++ % NOTES].note = (struct sm_note){ticket, frame, what};
    }
    os_unfair_lock_unlock(&l.lock);
}

// Either a note, or the frames up to the next one.
uint64_t sm_lend_read(float *out, size_t samples, struct sm_note *note) {
    *note = (struct sm_note){0};
    uint64_t n = 0;
    os_unfair_lock_lock(&l.lock);
    if (l.ring) {
        uint64_t end = l.put != l.got ? l.notes[l.got % NOTES].before : l.in;
        if (l.put != l.got && end == l.out) *note = l.notes[l.got++ % NOTES].note;
        else {
            n = end - l.out < samples / 2 ? end - l.out : samples / 2;
            for (uint64_t i = 0; i < n; i++, l.out++) memcpy(out + 2 * i, l.ring + 2 * (l.out % ROOM), 8);
        }
    }
    os_unfair_lock_unlock(&l.lock);
    return n;
}
