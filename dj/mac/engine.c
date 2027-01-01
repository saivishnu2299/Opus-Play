// memset_s
#define __STDC_WANT_LIB_EXT1__ 1
// Two decks and what lies between them. See dj.h.
//
// - `render` runs in Core Audio's callback: no lock, no memory, only copying and arithmetic. In pieces of BLOCK frames it
//   takes what is to be done, reads the tapes, and mixes.
// - A tape is what is in memory of one song. One thread at a time writes it, under `tapes`; the callback only reads what
//   lies between `lo` and `hi`. The callback never frees one: it puts it aside, and `dj_tidy` does.
// - What is decided at leisure is decided in Blood: where a song begins in the stream (feed.blood), its beat (beat.blood),
//   what a controller means (midi.blood).
// - Whoever wants something of a deck puts a wish into a queue. Every wish that breaks the sound off goes through a ghost:
//   the old sound dies away in 3 ms while the new one comes. So nothing clicks, whatever is pressed.
#include "dj.h"
#include <mach/mach_time.h>
#include <math.h>
#include <os/lock.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define BLOCK 64
#define GHOST 132            // frames in which the old sound dies away: 3 ms
#define SEAM 132             // the same where a loop goes back to its start
#define OPEN_STEP (1.0f / 44)   // a start keeps its attack: 1 ms
#define SHUT_STEP (1.0f / 176)
#define BIN 128              // frames in a step of the picture
#define HOP 256              // and in one of what the beat is found from
#define GRAIN 1024           // half a piece of the stretcher: 23 ms
#define REACH 529            // how far it looks for a place that fits: 12 ms
#define LATE 10000000ull     // the hand is followed so much later, so that all of its steps are here: 10 ms
#define WISHES 1024
#define STEPS 4096
#define TAIL 0.8             // seconds in which a deck fades whose stream has gone
#define LOOK 96              // frames the limiter sees ahead

#define ANY memory_order_relaxed

struct tape {
    int16_t *data;
    uint32_t size; // a power of two
    _Atomic int64_t lo, hi;
    _Atomic bool whole; // the song ends at `hi`
    uint8_t *loud, *bass;   // for the picture, by BIN
    float *beat;            // for the beat, by HOP
    // The writer's own
    float peak, low_peak, low_at, sum[3], was[3], band[4];
    uint32_t in_bin, in_hop;
    _Atomic int users;
};

// A place in a tape that is read, at the tape's own speed or stretched.
struct voice {
    struct tape *tape;
    double at;
    bool loop;
    double in, out;
    bool stretch, begun;
    double rate, pace; // as it ran last
    double from[2], step[2]; // the two pieces that overlap: where each began, how fast it is read
    uint32_t k;
};

struct wish { int32_t op, deck; double a, b; struct tape *tape; uint64_t song; };
enum { W_TAPE = 100, W_EJECT, W_PAD, W_FADE, W_CROSS, W_GRID };
struct step { uint64_t at; double by; };

struct band { float a1, a2, a3, k; float s1[2], s2[2]; }; // a state variable filter
struct cross4 { struct band a, b; };                       // Linkwitz and Riley's, 24 dB

struct deck {
    // The callback's
    struct voice now, ghost;
    uint32_t ghost_left;
    float gate;
    bool playing, touched, thirsty, ended, ends, cueing, keylock, sync, slip, looped;
    double rest; bool resting;
    double shadow;
    double wait; bool armed;
    double loop_in, loop_out, cue, stop_at;
    double pad_from[DJ_PADS], pad_to[DJ_PADS];
    int pad, pad_mode;
    double period, anchor;
    double lean;             // a little slower, to get ahead of its stream
    double tail, tail_all;   // how loud its last moments are, and how many seconds they have
    uint64_t song, jumps;
    double speed;            // the hand's, smoothed
    double hand; bool hand_on; uint64_t hand_at; double hand_seen;
    float bass, volume, trim, eq[3], filter, wet, eq_wet;
    struct cross4 low_lp, low_hp, high_lp, high_hp, fix_lp, fix_hp;
    struct band sweep;
    float level;
    double tempo_now, owed;
    float loud;
    // From any thread
    _Atomic float w_tempo, w_key, w_volume, w_trim, w_low, w_mid, w_high, w_filter;
    _Atomic bool w_keylock, w_slip, w_phones;
    struct step steps[STEPS];
    _Atomic uint32_t step_in, step_out;
    // What is shown
    _Atomic double s_pos, s_in, s_out, s_cue, s_tempo, s_period, s_anchor;
    _Atomic float s_level;
    _Atomic uint32_t s_flags;
    _Atomic int32_t s_pad;
    _Atomic uint8_t s_pads;
    _Atomic uint64_t s_song, s_jumps;
};

static struct {
    _Atomic bool open;
    _Atomic bool inside;
    struct deck deck[2];
    struct wish wishes[WISHES];
    _Atomic uint32_t wish_in, wish_out;
    os_unfair_lock wish_lock;
    struct tape *_Atomic aside[64];
    _Atomic uint32_t aside_in, aside_out;
    os_unfair_lock tapes;
    struct tape *on[2]; // under `tapes`: what lies on each deck, or is about to
    bool taken[2];      // the deck has it
    _Atomic float cross, phones, blend;
    _Atomic bool split;
    _Atomic int curve; _Atomic bool hold;
    float cross_now, cross_mid, volume; // what is heard of the fader, and the step before it
    bool glides; float bend[3];          // how much each curve counts just now
    double fade_left, fade_all; float fade_from, fade_to; bool fade_bass, fade_stop;
    _Atomic double s_fade;
    _Atomic uint32_t faded;
    float look[LOOK][2]; uint32_t look_at; float squash;
    _Atomic float s_level, s_squash, s_heard;
    _Atomic bool s_waits;
    float level;
} g = {.wish_lock = OS_UNFAIR_LOCK_INIT, .tapes = OS_UNFAIR_LOCK_INIT};

static float hann[GRAIN];
static mach_timebase_info_data_t base;
static uint64_t now_ns(void) { return (uint64_t)((__uint128_t)mach_absolute_time() * base.numer / base.denom); }

// ---- Tapes ----

static struct tape *tape_new(uint32_t size) {
    struct tape *t = calloc(1, sizeof *t);
    if (!t) return NULL;
    t->size = size;
    t->data = calloc(size, 4);
    t->loud = calloc(size / BIN, 1);
    t->bass = calloc(size / BIN, 1);
    t->beat = calloc(size / HOP, sizeof(float));
    atomic_store(&t->users, 1);
    if (t->data && t->loud && t->bass && t->beat) return t;
    free(t->data); free(t->loud); free(t->bass); free(t->beat); free(t);
    return NULL;
}

static void tape_free(struct tape *t) {
    memset_s(t->data, (size_t)t->size * 4, 0, (size_t)t->size * 4);
    free(t->data); free(t->loud); free(t->bass); free(t->beat); free(t);
}

// Not in the callback.
static void tape_drop(struct tape *t) { if (t && atomic_fetch_sub(&t->users, 1) == 1) tape_free(t); }

static void tape_start(struct tape *t, int64_t at) {
    atomic_store_explicit(&t->lo, at, ANY);
    atomic_store_explicit(&t->hi, at, memory_order_release);
}

static uint8_t byte_of(float x) { x = sqrtf(x) * 255; return x >= 255 ? 255 : x < 0 ? 0 : (uint8_t)x; }

// How loud three parts of the sound are, and by how much each grew: a beat makes them jump.
static void tape_hop(struct tape *t, int64_t hop) {
    float o = 0;
    static const float weight[3] = {1.0f, 0.6f, 0.8f};
    for (int b = 0; b < 3; b++) {
        float e = log10f(t->sum[b] / HOP + 1e-7f);
        float d = e - t->was[b];
        if (d > 0) o += weight[b] * d;
        t->was[b] = e > t->was[b] ? e : t->was[b] + (e - t->was[b]) * 0.35f;
        t->sum[b] = 0;
    }
    t->beat[(uint64_t)hop & (t->size / HOP - 1)] = o;
}

static void tape_put(struct tape *t, const float *in, size_t frames) {
    int64_t hi = atomic_load_explicit(&t->hi, ANY);
    int64_t lo = atomic_load_explicit(&t->lo, ANY);
    // First it is taken back, then written over. The callback is never near: `room` sees to that.
    int64_t least = hi + (int64_t)frames - (int64_t)t->size + 4096;
    if (least > lo) atomic_store_explicit(&t->lo, least, memory_order_seq_cst);
    uint32_t mask = t->size - 1;
    for (size_t i = 0; i < frames; i++, hi++) {
        float l = in[2 * i], r = in[2 * i + 1];
        int16_t *to = t->data + 2 * ((uint64_t)hi & mask);
        float x = l * 32768, y = r * 32768;
        to[0] = (int16_t)lrintf(x > 32767 ? 32767 : x < -32768 ? -32768 : x);
        to[1] = (int16_t)lrintf(y > 32767 ? 32767 : y < -32768 ? -32768 : y);
        float m = 0.5f * (l + r), p = fmaxf(fabsf(l), fabsf(r));
        t->band[0] += 0.0200f * (m - t->band[0]);
        t->band[1] += 0.0200f * (t->band[0] - t->band[1]);        // under 140 Hz
        t->band[2] += 0.2500f * (m - t->band[2]);                 // under 2 kHz
        float low = t->band[1], high = m - t->band[2], mid = t->band[2] - t->band[1];
        t->sum[0] += low * low; t->sum[1] += mid * mid; t->sum[2] += high * high;
        if (p > t->peak) t->peak = p;
        if (fabsf(low) > t->low_peak) t->low_peak = fabsf(low);
        if (((hi + 1) & (BIN - 1)) == 0) {
            uint64_t bin = (uint64_t)hi / BIN & (t->size / BIN - 1);
            t->loud[bin] = byte_of(t->peak); t->bass[bin] = byte_of(t->low_peak);
            t->peak = t->low_peak = 0;
        }
        if (((hi + 1) & (HOP - 1)) == 0) tape_hop(t, hi / HOP);
    }
    atomic_store_explicit(&t->hi, hi, memory_order_release);
}

// ---- Reading, in the callback ----

static inline void tap_at(const struct tape *t, int64_t i, int64_t lo, int64_t hi, float *o) REALTIME {
    if (i < lo || i >= hi) { o[0] = o[1] = 0; return; }
    const int16_t *p = t->data + 2 * ((uint64_t)i & (t->size - 1));
    o[0] = p[0] * (1 / 32768.f); o[1] = p[1] * (1 / 32768.f);
}

struct span { int64_t lo, hi; };
static struct span span_of(const struct tape *t) REALTIME {
    struct span s = {0, 0};
    if (t) { s.hi = atomic_load_explicit(&t->hi, memory_order_acquire); s.lo = atomic_load_explicit(&t->lo, memory_order_acquire); }
    return s;
}

// Between two frames: sixteen of them, weighed by a sinc under Kaiser's window, so that the highs stay as they are. On a
// frame it is that frame.
#define TAPS 16
#define PHASES 512
static float sinc[PHASES + 1][TAPS];
static void sinc_make(void) {
    for (int p = 0; p <= PHASES; p++) for (int k = 0; k < TAPS; k++) {
        double x = k - (TAPS / 2 - 1) - (double)p / PHASES, u = x / (TAPS / 2), i0 = 1, i1 = 1, t = 1, v = 1, beta = 7;
        double b = beta * sqrt(fmax(0, 1 - u * u));
        for (int j = 1; j < 30; j++) { t *= b * b / (4.0 * j * j); i0 += t; v *= beta * beta / (4.0 * j * j); i1 += v; }
        sinc[p][k] = (float)((fabs(x) < 1e-9 ? 1 : sin(M_PI * x) / (M_PI * x)) * i0 / i1);
    }
}
static inline void read_at(const struct tape *t, struct span s, double q, float *o) REALTIME {
    int64_t i = (int64_t)floor(q);
    float f = (float)(q - (double)i);
    if (f == 0) { tap_at(t, i, s.lo, s.hi, o); return; }
    float at = f * PHASES, l = 0, r = 0;
    int p = (int)at;
    if (p >= PHASES) p = PHASES - 1;
    at -= (float)p;
    for (int k = 0; k < TAPS; k++) {
        float x[2], w = sinc[p][k] + (sinc[p + 1][k] - sinc[p][k]) * at;
        tap_at(t, i - (TAPS / 2 - 1) + k, s.lo, s.hi, x);
        l += x[0] * w; r += x[1] * w;
    }
    o[0] = l; o[1] = r;
}

// The same going round in the voice's loop: the last 3 ms before its end melt into those before its start.
static inline void voice_at(const struct voice *v, struct span s, double q, float *o) REALTIME {
    if (!v->loop) { read_at(v->tape, s, q, o); return; }
    double len = v->out - v->in;
    if (q >= v->out) q -= len * (floor((q - v->out) / len) + 1);
    double seam = len * 0.25 < SEAM ? len * 0.25 : SEAM, left = v->out - q;
    read_at(v->tape, s, q, o);
    if (left < seam) {
        float w = (float)(left / seam), b[2];
        read_at(v->tape, s, q - len, b);
        o[0] = o[0] * w + b[0] * (1 - w);
        o[1] = o[1] * w + b[1] * (1 - w);
    }
}

static inline float mono_at(const struct voice *v, struct span s, double q) REALTIME {
    if (v->loop && q >= v->out) q -= (v->out - v->in) * (floor((q - v->out) / (v->out - v->in)) + 1);
    float o[2];
    tap_at(v->tape, (int64_t)q, s.lo, s.hi, o);
    return o[0] + o[1];
}

// How well the sound at `a` goes on where the one at `b` stops, 1 at best.
static float alike(const struct voice *v, struct span s, double a, double b, double step, int every) REALTIME {
    float ab = 0, aa = 1e-9f, bb = 1e-9f;
    for (int k = 0; k < GRAIN; k += every) {
        float x = mono_at(v, s, a + k * step), y = mono_at(v, s, b + k * step);
        ab += x * y; aa += x * x; bb += y * y;
    }
    return ab / sqrtf(aa * bb);
}

// Where the stretcher's next piece begins: straight on while that is near enough, else where it fits best.
static double next_piece(const struct voice *v, struct span s, double on, double step) REALTIME {
    double off = on - v->at;
    if (v->loop) { double len = v->out - v->in; off -= len * round(off / len); }
    if (fabs(off) <= REACH) return v->at + off;
    double best = 0; float top = -2;
    for (int d = -REACH; d <= REACH; d += 5) {
        float c = alike(v, s, v->at + d, on, step, 12);
        if (c > top) { top = c; best = d; }
    }
    double mid = best;
    for (int d = -4; d <= 4; d++) {
        float c = alike(v, s, v->at + mid + d, on, step, 4);
        if (c > top) { top = c; best = mid + d; }
    }
    return v->at + best;
}

// Adds `n` frames of a voice to `out`, its loudness going from g0 to g1. `rate`: how fast the song goes by; `step`: how fast
// it is read, which is its pitch.
static void voice_run(struct voice *v, float *out, uint32_t n, double rate, double step, float g0, float g1) REALTIME {
    v->rate = rate; v->pace = step;
    if (!v->tape || !n) return;
    struct span s = span_of(v->tape);
    float gain = g0, by = (g1 - g0) / (float)n;
    double len = v->out - v->in;
    if (!v->stretch) {
        for (uint32_t i = 0; i < n; i++, gain += by) {
            float o[2];
            voice_at(v, s, v->at, o);
            out[2 * i] += o[0] * gain; out[2 * i + 1] += o[1] * gain;
            v->at += rate;
            if (v->loop && v->at >= v->out) v->at -= len;
        }
        return;
    }
    for (uint32_t i = 0; i < n; i++, gain += by) {
        if (!v->begun) {
            v->begun = true; v->k = 0;
            v->from[0] = v->at - GRAIN * step; v->from[1] = v->at; v->step[0] = v->step[1] = step;
        } else if (v->k == GRAIN) {
            double on = v->from[1] + GRAIN * v->step[1];
            v->from[0] = v->from[1]; v->step[0] = v->step[1];
            v->from[1] = next_piece(v, s, on, step); v->step[1] = step;
            v->k = 0;
        }
        float a[2], b[2], w = hann[v->k];
        voice_at(v, s, v->from[0] + (GRAIN + v->k) * v->step[0], a);
        voice_at(v, s, v->from[1] + v->k * v->step[1], b);
        out[2 * i] += (a[0] + (b[0] - a[0]) * w) * gain;
        out[2 * i + 1] += (a[1] + (b[1] - a[1]) * w) * gain;
        v->k++;
        v->at += rate;
        if (v->loop && v->at >= v->out) v->at -= len;
    }
}

// ---- Tone ----

static void band_set(struct band *f, float hz, float q) REALTIME {
    float w = tanf((float)M_PI * hz / DJ_RATE);
    f->k = 1 / q; f->a1 = 1 / (1 + w * (w + f->k)); f->a2 = w * f->a1; f->a3 = w * f->a2;
}
static inline void band_run(struct band *f, int c, float x, float *low, float *high) REALTIME {
    float v3 = x - f->s2[c], v1 = f->a1 * f->s1[c] + f->a2 * v3, v2 = f->s2[c] + f->a2 * f->s1[c] + f->a3 * v3;
    f->s1[c] = 2 * v1 - f->s1[c]; f->s2[c] = 2 * v2 - f->s2[c];
    *low = v2; *high = x - f->k * v1 - v2;
}
static inline float low4(struct cross4 *f, int c, float x) REALTIME { float l, h; band_run(&f->a, c, x, &l, &h); band_run(&f->b, c, l, &l, &h); return l; }
static inline float high4(struct cross4 *f, int c, float x) REALTIME { float l, h; band_run(&f->a, c, x, &l, &h); band_run(&f->b, c, h, &l, &h); return h; }
static void cross_set(struct cross4 *f, float hz) { band_set(&f->a, hz, 0.70710678f); band_set(&f->b, hz, 0.70710678f); }

// A knob from 0 to 1: silent at 0, as it is in the middle, twice as loud at 1.
static float knob(float v) REALTIME { return v < 0.5f ? (2 * v) * (2 * v) : 1 + 2 * (v - 0.5f); }
static inline float near(float a, float to, float by) REALTIME { return a + (to - a) * by; }

static void tone(struct deck *d, float *x, uint32_t n) REALTIME {
    float want[3] = {knob(atomic_load_explicit(&d->w_low, ANY)) * d->bass, knob(atomic_load_explicit(&d->w_mid, ANY)), knob(atomic_load_explicit(&d->w_high, ANY))};
    float trim = knob(atomic_load_explicit(&d->w_trim, ANY)), sweep = atomic_load_explicit(&d->w_filter, ANY);
    bool plain = true;
    for (int b = 0; b < 3; b++) if (fabsf(want[b] - 1) > 0.004f || fabsf(d->eq[b] - 1) > 0.004f) plain = false;
    float eq_wet = plain ? 0 : 1;
    sweep = (sweep - 0.5f) * 2;
    d->filter = near(d->filter, sweep, 0.12f);
    bool swept = fabsf(sweep) > 0.03f;
    if (fabsf(d->filter) > 0.015f) {
        float f = d->filter, hz = f < 0 ? 18000 * powf(0.0045f, -f) : 20 * powf(400.f, f);
        band_set(&d->sweep, hz, 0.9f);
    }
    for (uint32_t i = 0; i < n; i++) {
        for (int b = 0; b < 3; b++) d->eq[b] = near(d->eq[b], want[b], 0.004f);
        d->trim = near(d->trim, trim, 0.004f);
        d->eq_wet = near(d->eq_wet, eq_wet, 0.004f);
        d->wet = near(d->wet, swept ? 1 : 0, 0.004f);
        for (int c = 0; c < 2; c++) {
            float y = x[2 * i + c] * d->trim, in = y + 1e-20f;
            float low = low4(&d->low_lp, c, in), rest = high4(&d->low_hp, c, in);
            low = low4(&d->fix_lp, c, low) + high4(&d->fix_hp, c, low);
            float mid = low4(&d->high_lp, c, rest), high = high4(&d->high_hp, c, rest);
            if (d->eq_wet > 0.0005f) y += (low * d->eq[0] + mid * d->eq[1] + high * d->eq[2] - in) * d->eq_wet;
            float l, h;
            band_run(&d->sweep, c, y, &l, &h);
            if (d->wet > 0.0005f) y += ((d->filter < 0 ? l : h) - y) * d->wet;
            x[2 * i + c] = y;
        }
    }
}

// ---- A deck, in the callback ----

static void put_aside(struct tape *t) REALTIME {
    if (!t || atomic_fetch_sub_explicit(&t->users, 1, memory_order_acq_rel) != 1) return;
    uint32_t i = atomic_load_explicit(&g.aside_in, ANY);
    atomic_store_explicit(&g.aside[i % 64], t, memory_order_release);
    atomic_store_explicit(&g.aside_in, i + 1, memory_order_release);
}

static void ghost_end(struct deck *d) REALTIME { put_aside(d->ghost.tape); d->ghost.tape = NULL; d->ghost_left = 0; }

// What sounds now dies away from here on; `now` may be changed at will.
static void ghost(struct deck *d) REALTIME {
    if (d->ghost_left) ghost_end(d);
    if (!d->now.tape || d->gate <= 0) return;
    d->ghost = d->now;
    atomic_fetch_add_explicit(&d->now.tape->users, 1, ANY);
    d->ghost_left = GHOST;
}

static void loop_as_told(struct deck *d) REALTIME {
    d->now.loop = d->looped && d->loop_out - d->loop_in >= 64;
    d->now.in = d->loop_in; d->now.out = d->loop_out;
}

static void jump(struct deck *d, double to) REALTIME {
    ghost(d);
    d->now.at = to; d->now.begun = false;
    d->ended = d->thirsty = false; d->resting = false;
    d->shadow = to;
    d->jumps++;
}

static void loop_off(struct deck *d) REALTIME { if (d->looped) { ghost(d); d->looped = false; loop_as_told(d); } }

static void loop_to(struct deck *d, double in, double out) REALTIME {
    if (out - in < 64) out = in + 64;
    ghost(d);
    d->loop_in = in; d->loop_out = out; d->looped = true;
    loop_as_told(d);
    // Past its end already: round once.
    if (d->now.at >= out) d->now.at = in + fmod(d->now.at - in, out - in);
}

static double phase(const struct deck *d, double at) REALTIME { double p = (at - d->anchor) / d->period; return p - floor(p); }

static void play(struct deck *d, struct deck *other, bool on, bool wait) REALTIME {
    if (on) {
        if (!d->now.tape) return;
        if (d->ended) jump(d, d->cue);
        if (d->resting) { d->now.at = d->rest; d->now.begun = false; d->resting = false; }
        if (!d->playing) d->shadow = d->now.at;
        d->playing = true; d->armed = false;
        if (wait && other->playing && other->period > 0 && d->period > 0 && other->gate > 0 && !other->touched) {
            double p = phase(d, d->now.at) - phase(other, other->now.at);
            p -= floor(p);
            if (p > 0.02 && p < 0.98) { d->wait = p * other->period / other->tempo_now; d->armed = true; }
        }
    } else if (d->playing || d->armed) {
        d->playing = d->armed = false; d->wait = 0;
        d->rest = d->now.at; d->resting = true;
    }
}

static void do_wish(struct wish *w) REALTIME {
    struct deck *d = &g.deck[w->deck], *other = &g.deck[!w->deck];
    double a = w->a, b = w->b;
    switch (w->op) {
    case W_TAPE: {
        bool other_song = b != 0;
        ghost(d);
        put_aside(d->now.tape);
        d->now.tape = w->tape;
        if (other_song) {
            d->looped = d->ends = false; d->loop_in = d->loop_out = 0;
            d->cue = a; d->stop_at = 0; d->pad = -1;
            d->song = w->song; d->bass = 1; d->period = 0; d->owed = 0;
            for (int i = 0; i < DJ_PADS; i++) d->pad_from[i] = -1;
            loop_as_told(d);
        }
        d->lean = d->tail = 1;
        d->now.at = a; d->now.begun = false;
        d->thirsty = d->ended = d->resting = false;
        d->shadow = a;
        d->jumps++;
        break;
    }
    case W_EJECT:
        ghost(d);
        put_aside(d->now.tape);
        d->now.tape = NULL;
        d->playing = d->looped = d->ends = d->armed = d->ended = d->resting = false;
        loop_as_told(d);
        d->song = 0; d->period = 0; d->pad = -1; d->stop_at = 0; d->owed = 0;
        d->now.at = d->cue = d->loop_in = d->loop_out = 0;
        for (int i = 0; i < DJ_PADS; i++) d->pad_from[i] = -1;
        break;
    case W_PAD: d->pad_from[(int)a & 7] = b; memcpy(&d->pad_to[(int)a & 7], &w->song, 8); break;
    case W_GRID: d->period = a; d->anchor = b; break;
    case W_FADE:
        g.fade_from = g.cross_now; g.fade_to = w->deck ? 1 : 0;
        g.fade_left = g.fade_all = a < 64 ? 64 : a;
        g.fade_bass = (int)b & 1; g.fade_stop = (int)b & 2;
        g.glides = false;
        if (g.fade_bass) d->bass = 0;
        break;
    // Said once more: a fade that still ran may have written over it. The basses come back by themselves.
    case W_CROSS: g.fade_left = 0; atomic_store_explicit(&g.cross, (float)a, ANY); break;
    case DJ_PLAY: play(d, other, a < 0 ? !d->playing : a > 0, b != 0); if (d->playing) d->stop_at = 0, d->pad = -1; break;
    case DJ_JUMP: jump(d, a); d->stop_at = 0; d->pad = -1; break;
    case DJ_SET_LOOP: loop_to(d, a, b); break;
    case DJ_LOOP_ON: {
        bool on = a < 0 ? !d->looped : a > 0;
        if (!on) { if (d->slip) { double to = d->shadow; loop_off(d); jump(d, to); } else loop_off(d); }
        else if (d->loop_out > d->loop_in) { double at = d->now.at; loop_to(d, d->loop_in, d->loop_out); if (at < d->loop_in - DJ_RATE || at > d->loop_out) jump(d, d->loop_in); }
        break;
    }
    case DJ_LOOP_BEATS: {
        double p = d->period > 0 ? d->period : DJ_RATE / 2, in = d->now.at;
        if (d->period > 0) in -= phase(d, in) * p;
        if (in < 0) in += p;
        loop_to(d, in, in + a * p);
        break;
    }
    case DJ_LOOP_BY: if (d->loop_out > d->loop_in) {
        double len = (d->loop_out - d->loop_in) * a;
        if (len >= 256 && len <= 60.0 * DJ_RATE) { if (d->looped) loop_to(d, d->loop_in, d->loop_in + len); else d->loop_out = d->loop_in + len; }
        break;
    }
    case DJ_CUE_DOWN:
        if (d->playing || d->armed) { play(d, other, false, false); jump(d, d->cue); d->gate = 0; }
        else {
            double at = d->resting ? d->rest : d->now.at;
            if (fabs(at - d->cue) < 32) { d->cueing = true; play(d, other, true, false); } else { d->cue = at; }
        }
        break;
    case DJ_CUE_UP: if (d->cueing) { d->cueing = false; play(d, other, false, false); jump(d, d->cue); d->gate = 0; } break;
    case DJ_SET_CUE: d->cue = a; break;
    case DJ_PAD_DOWN: {
        int i = (int)a & 7;
        if (d->pad_from[i] < 0) break;
        double from = d->pad_from[i], to = d->pad_to[i];
        bool piece = d->pad_mode && to > from + 64;
        double slipped = d->shadow;
        if (piece) d->looped = false;
        jump(d, from);
        loop_as_told(d);
        d->now.loop = d->now.loop && !piece;
        if (piece && d->pad_mode == 2) { d->now.loop = true; d->now.in = from; d->now.out = to; }
        d->stop_at = piece && d->pad_mode == 1 ? to : 0;
        if (d->slip && d->playing) d->shadow = slipped;
        d->playing = true; d->armed = false; d->wait = 0;
        d->pad = i;
        break;
    }
    case DJ_PAD_UP: if (d->slip && d->pad >= 0 && d->pad_mode == 0) { jump(d, d->shadow); d->pad = -1; } break;
    case DJ_PAD_MODE: d->pad_mode = (int)a; break;
    case DJ_TOUCH:
        if (a > 0 && !d->touched) {
            if (d->resting) { d->now.at = d->rest; d->resting = false; }
            ghost(d);
            if (!d->playing) d->shadow = d->now.at;
            d->now.loop = false; d->now.stretch = false;
            d->touched = true; d->hand_on = false; d->speed = 0;
            atomic_store_explicit(&d->step_out, atomic_load_explicit(&d->step_in, memory_order_acquire), memory_order_release);
        } else if (a <= 0 && d->touched) {
            ghost(d);
            d->touched = false; d->now.begun = false;
            loop_as_told(d);
            if (d->now.loop && d->now.at >= d->now.out) d->now.at = d->loop_in + fmod(d->now.at - d->loop_in, d->loop_out - d->loop_in);
            if (d->slip && d->playing) { d->now.at = d->shadow; }
            else if (!d->playing) { d->rest = d->now.at; d->resting = true; d->gate = 0; d->ghost_left = d->ghost.tape ? GHOST : 0; }
            d->shadow = d->now.at;
        }
        break;
    case DJ_SYNC_ON:
        d->sync = a < 0 ? !d->sync : a > 0;
        if (d->sync) {
            other->sync = false;
            if (d->playing && other->playing && d->period > 0 && other->period > 0) {
                double p = phase(other, other->now.at) - phase(d, d->now.at);
                p -= round(p);
                if (fabs(p) > 0.01) jump(d, d->now.at + p * d->period);
            }
        }
        break;
    case DJ_ENDS: d->ends = a > 0; d->tail_all = 0; break;
    case DJ_NUDGE: if (!d->touched) { if (d->resting) d->rest += a; else if (d->playing) d->owed += a; else { d->now.at = fmax(0, d->now.at + a); d->now.begun = false; } } break;
    }
}

// The other deck's speed, in this deck's beats, and a little more or less until both beats fall together.
static double follow(struct deck *d, struct deck *other, double wish) REALTIME {
    if (!d->sync || d->period <= 0 || other->period <= 0 || !other->now.tape) return wish;
    double theirs = other->period / other->tempo_now, beat = theirs;
    double t = d->period / beat;
    if (t > 1.45) { t /= 2; beat *= 2; } else if (t < 0.69) { t *= 2; beat /= 2; }
    if (d->playing && other->playing && !d->touched && !other->touched && !d->armed) {
        double p = phase(other, other->now.at) - phase(d, d->now.at);
        p -= round(p);
        double by = p * 0.12;
        t *= 1 + (by > 0.012 ? 0.012 : by < -0.012 ? -0.012 : by);
    }
    return t;
}

// A stream may come no faster than it is played. Faster than that a deck turns only as long as it has something ahead.
static double within(double tempo, double ahead) REALTIME {
    if (tempo <= 1 || ahead >= 1.3) return tempo;
    return 1 + (tempo - 1) * (ahead > 0.3 ? ahead - 0.3 : 0);
}

// And by itself it would never get ahead. So it turns a little slower until it is twelve seconds ahead, which nobody hears:
// what it gains is how long two songs can be mixed when the next one needs the stream. Almost dry, it slows down more rather
// than break off.
static double lean(struct deck *d, const struct deck *other, double ahead, uint32_t n) REALTIME {
    double to = 1;
    if (ahead < 12 && !other->playing) to -= 0.015 * (ahead > 11 ? 12 - ahead : 1);
    if (ahead < 0.12) to -= 0.05 * (ahead > 0.06 ? (0.12 - ahead) / 0.06 : 1);
    double most = (to < 0.98 ? 0.5 : 0.02) * n / DJ_RATE; // so gently that it doesn't show
    d->lean += to - d->lean > most ? most : to - d->lean < -most ? -most : to - d->lean;
    return d->lean;
}

// Follows the hand: where the record should be at the end of this piece.
static double hand(struct deck *d, uint64_t until) REALTIME {
    uint32_t out = atomic_load_explicit(&d->step_out, ANY), in = atomic_load_explicit(&d->step_in, memory_order_acquire);
    double by = 0;
    if (!d->hand_on) { d->hand_on = true; d->hand_at = until > LATE ? until : 0; d->hand_seen = 0; }
    while (out != in) {
        struct step *s = &d->steps[out % STEPS];
        if (s->at <= until) { by += s->by - d->hand_seen; d->hand_seen = 0; d->hand_at = s->at; out++; continue; }
        // Between two steps the hand went evenly; but not over a rest of more than 30 ms.
        uint64_t from = s->at - d->hand_at > 30000000 ? s->at - 30000000 : d->hand_at;
        if (until > from) {
            double part = s->by * ((double)(until - from) / (double)(s->at - from));
            by += part - d->hand_seen; d->hand_seen = part;
        }
        break;
    }
    atomic_store_explicit(&d->step_out, out, memory_order_release);
    return by;
}

static void deck_run(struct deck *d, struct deck *other, float *out, uint32_t n, uint64_t at) REALTIME {
    memset(out, 0, n * 8);
    double wish = atomic_load_explicit(&d->w_tempo, ANY), key = atomic_load_explicit(&d->w_key, ANY);
    d->keylock = atomic_load_explicit(&d->w_keylock, ANY); d->slip = atomic_load_explicit(&d->w_slip, ANY);
    struct span s = span_of(d->now.tape);
    bool whole = d->now.tape && atomic_load_explicit(&d->now.tape->whole, memory_order_acquire);
    // What is still ahead of it in memory, in seconds; where nothing can run out, a long time.
    bool runs = d->now.tape && d->playing && !d->touched && !whole && !(d->now.loop && d->now.out <= (double)s.hi);
    double ahead = runs ? fmax((double)s.hi - d->now.at, 0) / DJ_RATE : 1e9;
    double tempo = within(follow(d, other, wish), d->ends ? 1e9 : ahead);
    d->tempo_now = tempo;
    double leaned = lean(d, other, d->ends ? 1e9 : ahead, n);
    tempo *= leaned;
    uint32_t skip = 0;
    if (d->armed) {
        if (d->wait >= n) { d->wait -= n; goto silence; }
        skip = (uint32_t)d->wait; d->wait = 0; d->armed = false;
        d->gate = 0;
    }
    if (d->now.tape) {
        double rate = tempo, step = d->keylock ? leaned : tempo; // that little is the record's own, not stretched
        float loud = 1;
        if (key != 0) step *= exp2(key / 12);
        bool stretch = !d->touched && fabs(step - rate) > 1e-6;
        if (d->touched) {
            double by = hand(d, at > LATE ? at - LATE + (uint64_t)n * 1000000000 / DJ_RATE : 0);
            double to = d->now.at + by;
            if (to < s.lo) by = s.lo - d->now.at;
            if (to > s.hi - 4) by = (double)(s.hi - 4) - d->now.at;
            rate = by / n; step = rate;
            d->speed = near((float)d->speed, (float)fabs(rate), 0.35f);
            loud = d->speed > 0.06 ? 1 : (float)(d->speed / 0.06);
        }
        else if (d->owed != 0) {
            // A push at the edge of the record: a little faster until it is made up.
            double by = d->owed * 0.04, most = 0.08 * n;
            if (fabs(by) > most) by = by < 0 ? -most : most;
            if (fabs(d->owed) < 0.5) by = d->owed;
            d->owed -= by; rate += by / n; if (!d->keylock) step += by / n;
        }
        if (stretch != d->now.stretch) { ghost(d); d->now.stretch = stretch; d->now.begun = false; }
        bool wants = d->touched || d->playing;
        // The sound ends here: at the song's end it is over; else it waits in silence until there is enough to go on.
        if (!d->touched && d->playing) {
            double need = stretch ? GRAIN * step * 2 + REACH + 2 * BLOCK : 4 * BLOCK;
            double left = (double)s.hi - d->now.at;
            if (whole) {
                if (left <= 2 && !d->now.loop) { d->playing = false; d->ended = true; d->thirsty = false; d->rest = (double)s.hi; d->resting = false; wants = false; }
            } else if (d->thirsty) {
                if (left > need + DJ_RATE * 0.3) d->thirsty = false;
            } else if (left < need && !(d->now.loop && d->now.out <= (double)s.hi)) d->thirsty = true;
            if (d->thirsty) wants = false;
        } else if (!d->playing) d->thirsty = false;
        if (d->stop_at > 0 && d->playing && !d->touched && d->now.at + rate * n >= d->stop_at) {
            // One shot: it stops, and stands at the start of its piece again.
            d->rest = d->pad >= 0 ? d->pad_from[d->pad] : d->cue; d->resting = true;
            d->playing = false; d->stop_at = 0; d->pad = -1; wants = false;
        }
        // The stream has gone to the other deck: the last of the sound fades, instead of breaking off.
        if (d->playing && !d->touched) {
            // From where it is now: with less than that in hand it goes down faster, but not at once.
            if (d->ends && ahead < 1e8 && d->tail_all <= 0) d->tail_all = fmin(TAIL, fmax(ahead, 0.02));
            double tail = d->ends && ahead < 1e8 ? fmin(1, ahead / d->tail_all) : 1, most = (double)n / (0.05 * DJ_RATE);
            d->tail = tail < d->tail ? tail : fmin(tail, d->tail + most);
            loud *= (float)(d->tail * d->tail * (3 - 2 * d->tail));
        } else d->tail = 1;
        float to = wants ? fminf(1, d->gate + OPEN_STEP * (float)(n - skip)) : fmaxf(0, d->gate - SHUT_STEP * (float)n);
        if ((d->gate > 0 || to > 0) && !(d->thirsty && d->gate <= 0)) {
            float *o = out + 2 * skip; uint32_t m = n - skip;
            if (d->ghost_left) {
                float a = 1 - (float)d->ghost_left / GHOST, b = 1 - (float)(d->ghost_left > m ? d->ghost_left - m : 0) / GHOST;
                voice_run(&d->now, o, m, rate, step, d->gate * d->loud * a, to * loud * b);
            } else voice_run(&d->now, o, m, rate, step, d->gate * d->loud, to * loud);
        } else if (d->touched) d->now.at += rate * n;
        d->gate = to; d->loud = loud;
        if (d->touched) { double most = (double)s.hi - 4; if (d->now.at > most) d->now.at = most; if (d->now.at < s.lo) d->now.at = s.lo; }
        if (to <= 0 && !d->playing && !d->touched && d->resting) { d->now.at = d->rest; d->now.begun = false; d->resting = false; }
        if (d->playing) d->shadow += tempo * n;
    }
silence:
    if (d->ghost_left) {
        uint32_t m = d->ghost_left < n ? d->ghost_left : n;
        voice_run(&d->ghost, out, m, d->ghost.rate, d->ghost.pace, (float)d->ghost_left / GHOST, (float)(d->ghost_left - m) / GHOST);
        d->ghost_left -= m;
        if (!d->ghost_left) ghost_end(d);
    }
}

static void show(struct deck *d) REALTIME {
    atomic_store_explicit(&d->s_pos, d->resting ? d->rest : d->now.at, ANY);
    atomic_store_explicit(&d->s_in, d->loop_in, ANY); atomic_store_explicit(&d->s_out, d->loop_out, ANY);
    atomic_store_explicit(&d->s_cue, d->cue, ANY); atomic_store_explicit(&d->s_tempo, d->tempo_now, ANY);
    atomic_store_explicit(&d->s_period, d->period, ANY); atomic_store_explicit(&d->s_anchor, d->anchor, ANY);
    atomic_store_explicit(&d->s_level, d->level, ANY); atomic_store_explicit(&d->s_pad, d->pad, ANY);
    atomic_store_explicit(&d->s_song, d->song, ANY); atomic_store_explicit(&d->s_jumps, d->jumps, ANY);
    uint8_t pads = 0;
    for (int i = 0; i < DJ_PADS; i++) if (d->pad_from[i] >= 0) pads |= (uint8_t)(1 << i);
    atomic_store_explicit(&d->s_pads, pads, ANY);
    bool whole = d->now.tape && atomic_load_explicit(&d->now.tape->whole, ANY);
    uint32_t f = (d->now.tape ? DJ_LOADED : 0) | (d->playing ? DJ_PLAYING : 0) | (d->looped ? DJ_LOOP : 0) |
        (d->touched ? DJ_TOUCHED : 0) | (d->thirsty ? DJ_THIRSTY : 0) | (d->ended ? DJ_ENDED : 0) | (d->armed ? DJ_ARMED : 0) |
        (d->sync ? DJ_SYNC : 0) | (whole ? DJ_WHOLE : 0) | (d->cueing ? DJ_CUEING : 0);
    atomic_store_explicit(&d->s_flags, f, memory_order_release);
}

// ---- The crossfader ----

// How loud a deck is, `at` from 0, where it is silent, to 1. Smooth: both together are as loud as one. Full: in the middle
// both are all there. Cut: a deck is there as soon as the fader leaves the other end, for scratching.
enum { SMOOTH, FULL, CUT };
static float curve(int of, float at) REALTIME {
    if (at <= 0) return 0;
    if (at >= 1) return 1;
    if (of == FULL) return at >= 0.5f ? 1 : sinf(at * (float)M_PI);
    if (of == CUT) return at >= 0.06f ? 1 : at / 0.06f;
    return sinf(at * (float)M_PI_2);
}
static float fader_gain(bool b, float x) REALTIME {
    float v = 0;
    for (int k = 0; k < 3; k++) if (g.bend[k] > 0) v += g.bend[k] * curve(k, b ? x : 1 - x);
    return v;
}
static bool sounds(const struct deck *d) REALTIME { return d->now.tape && d->playing && !d->armed && !d->thirsty; }

// Where the hand has the fader, as far as it may be heard. With `hold` a fader that goes to a deck which has no sound yet
// takes nothing away from the one that has: it waits, and when the other one comes in it glides to where the hand is.
static float hand_has(void) REALTIME {
    float want = atomic_load_explicit(&g.cross, ANY);
    bool a = sounds(&g.deck[0]), b = sounds(&g.deck[1]);
    if (!atomic_load_explicit(&g.hold, ANY) || a == b) return want;
    float stays = a ? fminf(want, g.cross_now) : fmaxf(want, g.cross_now);
    if (fabsf(stays - want) > 0.01f) g.glides = true;
    return stays;
}

// A hand comes in steps, a mouse's sixty times a second: they are rounded off twice, so that the loudness has no edge. What
// goes far at once is meant to be a cut, and takes 6 ms.
#define GLIDE 1.5 // seconds from one end to the other
static float hand_moves(uint32_t n) REALTIME {
    float want = hand_has(), x0 = g.cross_now;
    atomic_store_explicit(&g.s_waits, fabsf(want - atomic_load_explicit(&g.cross, ANY)) > 0.01f, ANY);
    if (g.glides) {
        float most = (float)(n / (GLIDE * DJ_RATE)), off = want - x0;
        if (fabsf(off) <= most) { g.glides = want != atomic_load_explicit(&g.cross, ANY); g.cross_mid = want; return want; }
        return g.cross_mid = x0 + (off > 0 ? most : -most);
    }
    float far = fabsf(want - g.cross_mid);
    g.cross_mid = near(g.cross_mid, want, 0.10f + 0.45f * fminf(1, far / 0.3f));
    far = fabsf(g.cross_mid - x0);
    float x1 = near(x0, g.cross_mid, 0.10f + 0.45f * fminf(1, far / 0.3f));
    if (fabsf(want - x1) < 0.0003f && fabsf(want - g.cross_mid) < 0.0003f) x1 = g.cross_mid = want;
    return x1;
}

static bool breaks(int op) REALTIME { return op != W_PAD && op != W_GRID && op != W_CROSS && op != DJ_ENDS && op != DJ_SET_CUE && op != DJ_PAD_MODE; }

void dj_render(void *none, float *out, uint32_t frames, uint64_t at, float volume) REALTIME {
    (void)none;
    atomic_store(&g.inside, true);
    if (!atomic_load(&g.open)) { atomic_store(&g.inside, false); return; }
    for (uint32_t done = 0; done < frames;) {
        uint32_t n = frames - done < BLOCK ? frames - done : BLOCK;
        uint32_t w = atomic_load_explicit(&g.wish_out, ANY), end = atomic_load_explicit(&g.wish_in, memory_order_acquire);
        while (w != end) {
            struct wish *x = &g.wishes[w % WISHES];
            // While a ghost dies away the next break waits: at most 3 ms.
            if (breaks(x->op) && g.deck[x->deck].ghost_left) break;
            do_wish(x);
            w++;
        }
        atomic_store_explicit(&g.wish_out, w, memory_order_release);

        float part[2][2 * BLOCK], phones[2 * BLOCK];
        uint64_t t = at + (uint64_t)done * 1000000000 / DJ_RATE;
        float x0 = g.cross_now, x1;
        if (g.fade_left > 0) {
            double was = g.fade_left;
            g.fade_left -= n; if (g.fade_left < 0) g.fade_left = 0;
            double p = 1 - g.fade_left / g.fade_all;
            // It never goes back on its way: from where it stands to the end.
            x1 = g.fade_from + (g.fade_to - g.fade_from) * (float)p;
            struct deck *in = &g.deck[g.fade_to > 0.5f], *of = &g.deck[g.fade_to <= 0.5f];
            if (g.fade_bass) { float want = p >= 0.5 ? 1 : 0; in->bass = near(in->bass, want, 0.02f); of->bass = near(of->bass, 1 - want, 0.02f); }
            if (g.fade_left <= 0 && was > 0) {
                in->bass = 1;
                if (g.fade_stop) { play(of, in, false, false); of->sync = false; }
                atomic_fetch_add_explicit(&g.faded, 1, memory_order_release);
            }
            atomic_store_explicit(&g.cross, x1, ANY);
            atomic_store_explicit(&g.s_waits, false, ANY);
            g.cross_mid = x1;
        } else {
            x1 = hand_moves(n);
            for (int i = 0; i < 2; i++) if (g.deck[i].bass < 1) { float b = near(g.deck[i].bass, 1, 0.02f); g.deck[i].bass = b > 0.999f ? 1 : b; }
        }
        g.cross_now = x1;
        float c0[2] = {fader_gain(false, x0), fader_gain(true, x0)};
        int shape = g.fade_left > 0 ? SMOOTH : atomic_load_explicit(&g.curve, ANY);
        for (int k = 0; k < 3; k++) { float to = k == shape, b = near(g.bend[k], to, 0.1f); g.bend[k] = fabsf(b - to) < 0.001f ? to : b; }
        float c1[2] = {fader_gain(false, x1), fader_gain(true, x1)};
        memset(phones, 0, sizeof phones);
        float *o = out + 2 * done, mix[2 * BLOCK];
        memset(mix, 0, sizeof mix);
        // The one that leads goes first: the other one follows where it is now.
        int first = g.deck[0].sync ? 1 : 0;
        for (int k = 0; k < 2; k++) {
            int i = k ? !first : first;
            struct deck *d = &g.deck[i];
            float *x = part[i];
            deck_run(d, &g.deck[!i], x, n, t);
            tone(d, x, n);
            float peak = 0;
            for (uint32_t j = 0; j < 2 * n; j++) peak = fmaxf(peak, fabsf(x[j]));
            d->level = peak > d->level ? peak : d->level * 0.985f;
            if (atomic_load_explicit(&d->w_phones, ANY)) for (uint32_t j = 0; j < 2 * n; j++) phones[j] += x[j];
            float v0 = d->volume, v1 = near(v0, atomic_load_explicit(&d->w_volume, ANY), 0.2f);
            d->volume = v1;
            float a = c0[i] * v0 * v0, b = c1[i] * v1 * v1;
            for (uint32_t j = 0; j < n; j++) {
                float q = a + (b - a) * (float)j / (float)n;
                mix[2 * j] += x[2 * j] * q; mix[2 * j + 1] += x[2 * j + 1] * q;
            }
        }
        for (int i = 0; i < 2; i++) show(&g.deck[i]);
        // Two songs may be too loud together: it sees that a little ahead and gives way.
        float vol = near(g.volume, volume, 0.25f), blend = atomic_load_explicit(&g.blend, ANY), loud = atomic_load_explicit(&g.phones, ANY);
        bool split = atomic_load_explicit(&g.split, ANY);
        float top = 0;
        for (uint32_t j = 0; j < n; j++) {
            float l = mix[2 * j], r = mix[2 * j + 1], p = fmaxf(fabsf(l), fabsf(r));
            float *was = g.look[g.look_at];
            float ol = was[0], or = was[1];
            was[0] = l; was[1] = r;
            g.look_at = (g.look_at + 1) % LOOK;
            float need = p > 0.985f ? 1 - 0.985f / p : 0;
            if (need > g.squash) g.squash += (need - g.squash) * 0.08f + 0.0002f; else g.squash += (need - g.squash) * 0.00006f;
            float k = 1 - g.squash;
            if (g.squash < 1e-5f) k = 1;
            ol *= k; or *= k;
            ol = ol > 1 ? 1 : ol < -1 ? -1 : ol; or = or > 1 ? 1 : or < -1 ? -1 : or;
            top = fmaxf(top, fmaxf(fabsf(ol), fabsf(or)));
            float v = g.volume + (vol - g.volume) * (float)j / (float)n;
            float pl = (phones[2 * j] + (ol - phones[2 * j]) * blend) * loud, pr = (phones[2 * j + 1] + (or - phones[2 * j + 1]) * blend) * loud;
            if (split) { o[2 * j] += 0.5f * (ol + or) * v; o[2 * j + 1] += 0.5f * (pl + pr); }
            else { o[2 * j] += ol * v; o[2 * j + 1] += or * v; }
            phones[2 * j] = pl; phones[2 * j + 1] = pr;
        }
        g.volume = vol;
        g.level = top > g.level ? top : g.level * 0.985f;
        if (dj_phones_on()) dj_phones_write(phones, n);
        done += n;
    }
    atomic_store_explicit(&g.s_fade, g.fade_left, ANY);
    atomic_store_explicit(&g.s_heard, g.cross_now, ANY);
    atomic_store_explicit(&g.s_level, g.level, ANY);
    atomic_store_explicit(&g.s_squash, g.squash, ANY);
    atomic_store(&g.inside, false);
}

// ---- What others ask for ----

static bool wish(struct wish w) {
    if (w.deck < 0 || w.deck > 1) return false;
    os_unfair_lock_lock(&g.wish_lock);
    uint32_t in = atomic_load_explicit(&g.wish_in, ANY);
    bool room = in - atomic_load_explicit(&g.wish_out, memory_order_acquire) < WISHES;
    if (room) { g.wishes[in % WISHES] = w; atomic_store_explicit(&g.wish_in, in + 1, memory_order_release); }
    os_unfair_lock_unlock(&g.wish_lock);
    return room;
}

void dj_do(int32_t deck, int32_t op, double a, double b) { if (op > 0 && op < W_TAPE && isfinite(a) && isfinite(b)) wish((struct wish){.op = op, .deck = deck, .a = a, .b = b}); }

void dj_pad(int32_t deck, int32_t pad, double start, double end) {
    if (pad < 0 || pad >= DJ_PADS) return;
    struct wish w = {.op = W_PAD, .deck = deck, .a = pad, .b = start};
    memcpy(&w.song, &end, 8);
    wish(w);
}

void dj_fade(int32_t to, double frames, int32_t bass, int32_t stop) { wish((struct wish){.op = W_FADE, .deck = to, .a = frames, .b = (bass ? 1 : 0) + (stop ? 2 : 0)}); }

static float unit(double x) { return x > 0 ? x < 1 ? (float)x : 1 : 0; }

void dj_set(int32_t deck, int32_t c, double x) {
    if (!isfinite(x)) return;
    if (c == DJ_CROSS) { atomic_store_explicit(&g.cross, unit(x), ANY); wish((struct wish){.op = W_CROSS, .a = unit(x)}); return; }
    if (c == DJ_CURVE) { atomic_store_explicit(&g.curve, x < 0.5 ? SMOOTH : x < 1.5 ? FULL : CUT, ANY); return; }
    if (c == DJ_HOLD) { atomic_store_explicit(&g.hold, x > 0.5, ANY); return; }
    if (c == DJ_PHONES_LEVEL) { atomic_store_explicit(&g.phones, unit(x), ANY); return; }
    if (c == DJ_BLEND) { atomic_store_explicit(&g.blend, unit(x), ANY); return; }
    if (deck < 0 || deck > 1) return;
    struct deck *d = &g.deck[deck];
    switch (c) {
    case DJ_TEMPO: atomic_store_explicit(&d->w_tempo, (float)fmin(2, fmax(0.5, x)), ANY); break;
    case DJ_KEY: atomic_store_explicit(&d->w_key, (float)fmin(12, fmax(-12, x)), ANY); break;
    case DJ_VOLUME: atomic_store_explicit(&d->w_volume, unit(x), ANY); break;
    case DJ_TRIM: atomic_store_explicit(&d->w_trim, unit(x), ANY); break;
    case DJ_LOW: atomic_store_explicit(&d->w_low, unit(x), ANY); break;
    case DJ_MID: atomic_store_explicit(&d->w_mid, unit(x), ANY); break;
    case DJ_HIGH: atomic_store_explicit(&d->w_high, unit(x), ANY); break;
    case DJ_FILTER: atomic_store_explicit(&d->w_filter, unit(x), ANY); break;
    case DJ_KEEP_KEY: atomic_store_explicit(&d->w_keylock, x > 0.5, ANY); break;
    case DJ_SLIPS: atomic_store_explicit(&d->w_slip, x > 0.5, ANY); break;
    case DJ_TO_PHONES: atomic_store_explicit(&d->w_phones, x > 0.5, ANY); break;
    }
}

void dj_split(int32_t on) { atomic_store(&g.split, on != 0); }

static os_unfair_lock step_lock = OS_UNFAIR_LOCK_INIT;
uint64_t dj_now(void) { return now_ns(); }
void dj_scratch(int32_t deck, uint64_t at, double by) {
    if (deck < 0 || deck > 1 || !isfinite(by)) return;
    struct deck *d = &g.deck[deck];
    os_unfair_lock_lock(&step_lock);
    uint32_t in = atomic_load_explicit(&d->step_in, ANY);
    if (in - atomic_load_explicit(&d->step_out, memory_order_acquire) < STEPS) {
        d->steps[in % STEPS] = (struct step){at ? at : now_ns(), by};
        atomic_store_explicit(&d->step_in, in + 1, memory_order_release);
    }
    os_unfair_lock_unlock(&step_lock);
}

void dj_deck_look(int32_t deck, struct dj_deck_state *o) {
    memset(o, 0, sizeof *o);
    o->pad = -1;
    if (deck < 0 || deck > 1) return;
    struct deck *d = &g.deck[deck];
    o->flags = atomic_load_explicit(&d->s_flags, memory_order_acquire);
    if (atomic_load_explicit(&d->w_keylock, ANY)) o->flags |= DJ_KEYLOCK;
    if (atomic_load_explicit(&d->w_slip, ANY)) o->flags |= DJ_SLIP;
    if (atomic_load_explicit(&d->w_phones, ANY)) o->flags |= DJ_PHONES;
    o->pos = atomic_load_explicit(&d->s_pos, ANY);
    o->in = atomic_load_explicit(&d->s_in, ANY); o->out = atomic_load_explicit(&d->s_out, ANY);
    o->cue = atomic_load_explicit(&d->s_cue, ANY); o->tempo = atomic_load_explicit(&d->s_tempo, ANY);
    o->period = atomic_load_explicit(&d->s_period, ANY); o->anchor = atomic_load_explicit(&d->s_anchor, ANY);
    o->wish = atomic_load_explicit(&d->w_tempo, ANY); o->key = atomic_load_explicit(&d->w_key, ANY);
    o->volume = atomic_load_explicit(&d->w_volume, ANY); o->trim = atomic_load_explicit(&d->w_trim, ANY);
    o->low = atomic_load_explicit(&d->w_low, ANY); o->mid = atomic_load_explicit(&d->w_mid, ANY); o->high = atomic_load_explicit(&d->w_high, ANY);
    o->filter = atomic_load_explicit(&d->w_filter, ANY); o->level = atomic_load_explicit(&d->s_level, ANY);
    o->pad = atomic_load_explicit(&d->s_pad, ANY);
    o->jumps = atomic_load_explicit(&d->s_jumps, ANY);
    o->song = atomic_load_explicit(&d->s_song, ANY);
    os_unfair_lock_lock(&g.tapes);
    if (g.on[deck]) { o->lo = (double)atomic_load(&g.on[deck]->lo); o->hi = (double)atomic_load(&g.on[deck]->hi); }
    os_unfair_lock_unlock(&g.tapes);
}

void dj_mix_look(struct dj_mix_state *o) {
    *o = (struct dj_mix_state){.fade_left = atomic_load(&g.s_fade), .cross = atomic_load(&g.cross), .level = atomic_load(&g.s_level), .phones = atomic_load(&g.phones),
        .blend = atomic_load(&g.blend), .squash = atomic_load(&g.s_squash), .faded = atomic_load(&g.faded), .split = atomic_load(&g.split),
        .heard = atomic_load(&g.s_heard), .waits = atomic_load(&g.s_waits)};
}

void dj_wave(int32_t deck, double from, double step, uint8_t *out, size_t bytes) {
    memset(out, 0, bytes);
    if (deck < 0 || deck > 1 || !(step >= 1) || !isfinite(from)) return;
    os_unfair_lock_lock(&g.tapes);
    struct tape *t = g.on[deck];
    if (t) {
        int64_t lo = atomic_load(&t->lo), hi = atomic_load(&t->hi);
        for (size_t i = 0; i + 1 < bytes; i += 2) {
            double a = from + (double)(i / 2) * step, b = a + step;
            if (b <= lo || a >= hi) continue;
            if (step >= 2 * BIN) {
                uint8_t top = 0, low = 0;
                int64_t x = (int64_t)floor(a / BIN), y = (int64_t)floor(b / BIN);
                for (; x < y; x++) {
                    if (x * BIN < lo || (x + 1) * BIN > hi) continue;
                    uint64_t k = (uint64_t)x & (t->size / BIN - 1);
                    if (t->loud[k] > top) top = t->loud[k];
                    if (t->bass[k] > low) low = t->bass[k];
                }
                out[i] = top ? top : 1; out[i + 1] = low;
            } else {
                float top = 0;
                for (int64_t x = (int64_t)a; x < (int64_t)b || x == (int64_t)a; x++) {
                    if (x < lo || x >= hi) continue;
                    const int16_t *p = t->data + 2 * ((uint64_t)x & (t->size - 1));
                    top = fmaxf(top, fmaxf(abs(p[0]), abs(p[1])) / 32768.f);
                }
                uint64_t k = (uint64_t)((int64_t)a / BIN) & (t->size / BIN - 1);
                out[i] = byte_of(top); if (!out[i]) out[i] = 1;
                out[i + 1] = t->bass[k] < out[i] ? t->bass[k] : out[i];
            }
        }
    }
    os_unfair_lock_unlock(&g.tapes);
}

// ---- What comes in ----

bool dj_tape(int32_t deck, uint64_t frames, double at) {
    if (deck < 0 || deck > 1 || !atomic_load(&g.open) || !isfinite(at)) return false;
    uint32_t size = 1u << 16;
    while (size < frames + 8192 && size < 1u << 26) size *= 2;
    struct tape *t = tape_new(size);
    if (!t) return false;
    tape_start(t, (int64_t)at);
    os_unfair_lock_lock(&g.tapes);
    struct tape *old = g.on[deck];
    g.on[deck] = t; g.taken[deck] = false;
    os_unfair_lock_unlock(&g.tapes);
    tape_drop(old);
    return true;
}

void dj_take(int32_t deck, uint64_t song, double at, int32_t other) {
    if (deck < 0 || deck > 1 || !isfinite(at)) return;
    os_unfair_lock_lock(&g.tapes);
    struct tape *t = g.on[deck];
    if (t && !g.taken[deck]) {
        atomic_fetch_add(&t->users, 1);
        if (wish((struct wish){.op = W_TAPE, .deck = deck, .a = at, .b = other != 0, .tape = t, .song = song})) g.taken[deck] = true;
        else atomic_fetch_sub(&t->users, 1);
    }
    os_unfair_lock_unlock(&g.tapes);
}

void dj_eject(int32_t deck) {
    if (deck < 0 || deck > 1) return;
    os_unfair_lock_lock(&g.tapes);
    struct tape *t = g.on[deck];
    g.on[deck] = NULL; g.taken[deck] = false;
    os_unfair_lock_unlock(&g.tapes);
    tape_drop(t);
    wish((struct wish){.op = W_EJECT, .deck = deck});
}

// How much may still be written: never over what the deck may go back to soon.
static uint64_t room(int deck, const struct tape *t) {
    int64_t lo = atomic_load(&t->lo), hi = atomic_load(&t->hi), keep = lo;
    struct deck *d = &g.deck[deck];
    if (g.taken[deck] && atomic_load_explicit(&d->s_flags, memory_order_acquire) & DJ_LOADED) {
        keep = (int64_t)atomic_load_explicit(&d->s_pos, ANY) - 20 * DJ_RATE;
        if (atomic_load(&d->s_flags) & DJ_LOOP) { int64_t in = (int64_t)atomic_load_explicit(&d->s_in, ANY) - DJ_RATE; if (in < keep) keep = in; }
    }
    if (keep < lo) keep = lo;
    if (keep > hi) keep = hi;
    int64_t left = (int64_t)t->size - 8192 - (hi - keep);
    return left > 0 ? (uint64_t)left : 0;
}

uint64_t dj_room(int32_t deck) {
    if (deck < 0 || deck > 1) return 0;
    os_unfair_lock_lock(&g.tapes);
    uint64_t n = g.on[deck] ? room(deck, g.on[deck]) : 0;
    os_unfair_lock_unlock(&g.tapes);
    return n;
}

uint64_t dj_put(int32_t deck, const float *in, size_t count) {
    if (deck < 0 || deck > 1) return 0;
    os_unfair_lock_lock(&g.tapes);
    struct tape *t = g.on[deck];
    uint64_t n = count / 2, most = t ? room(deck, t) : 0;
    if (n > most) n = most;
    if (n) tape_put(t, in, n);
    os_unfair_lock_unlock(&g.tapes);
    return n;
}

void dj_whole(int32_t deck, int32_t on) {
    if (deck < 0 || deck > 1) return;
    os_unfair_lock_lock(&g.tapes);
    if (g.on[deck]) atomic_store_explicit(&g.on[deck]->whole, on != 0, memory_order_release);
    os_unfair_lock_unlock(&g.tapes);
}

uint64_t dj_copy(int32_t deck, double from, float *out, size_t count) {
    memset(out, 0, count * 4);
    if (deck < 0 || deck > 1 || !isfinite(from)) return 0;
    uint64_t had = 0;
    os_unfair_lock_lock(&g.tapes);
    struct tape *t = g.on[deck];
    if (t) for (size_t i = 0; i < count / 2; i++) {
        int64_t k = (int64_t)from + (int64_t)i;
        if (k < atomic_load_explicit(&t->lo, ANY) || k >= atomic_load_explicit(&t->hi, ANY)) continue;
        const int16_t *p = t->data + 2 * ((uint64_t)k & (t->size - 1));
        out[2 * i] = p[0] / 32768.f; out[2 * i + 1] = p[1] / 32768.f;
        had++;
    }
    os_unfair_lock_unlock(&g.tapes);
    return had;
}

uint64_t dj_onsets(int32_t deck, uint64_t from, float *out, size_t count) {
    memset(out, 0, count * 4);
    if (deck < 0 || deck > 1) return 0;
    uint64_t had = 0;
    os_unfair_lock_lock(&g.tapes);
    struct tape *t = g.on[deck];
    // The first of a tape has nothing before it to have grown from.
    if (t) { uint64_t lo = (uint64_t)atomic_load(&t->lo) / HOP + 2, hi = (uint64_t)atomic_load(&t->hi) / HOP;
        for (size_t i = 0; i < count; i++) if (from + i >= lo && from + i < hi) { out[i] = t->beat[(from + i) & (t->size / HOP - 1)]; had++; } }
    os_unfair_lock_unlock(&g.tapes);
    return had;
}

uint64_t dj_onsets_of(const float *in, size_t samples, float *out, size_t count) {
    memset(out, 0, count * 4);
    uint32_t size = 1u << 16;
    while (size < samples / 2 + 8192 && size < 1u << 23) size <<= 1;
    size_t n = samples / 2 < size - 8192 ? samples / 2 : size - 8192;
    struct tape *t = tape_new(size);
    if (!t) return 0;
    tape_start(t, 0);
    tape_put(t, in, n);
    uint64_t had = 0;
    for (size_t i = 2; i < count && i < n / HOP; i++) { out[i] = t->beat[i]; had++; }
    tape_free(t);
    return had;
}

void dj_grid(int32_t deck, double period, double anchor) { if (period >= 0 && isfinite(period) && isfinite(anchor)) wish((struct wish){.op = W_GRID, .deck = deck, .a = period, .b = anchor}); }

uint8_t dj_pads_set(int32_t deck) { return deck < 0 || deck > 1 ? 0 : atomic_load(&g.deck[deck].s_pads); }

// ---- From the beginning to the end ----

void dj_tidy(void) {
    uint32_t i = atomic_load(&g.aside_out);
    while (i != atomic_load_explicit(&g.aside_in, memory_order_acquire)) { tape_free(atomic_load(&g.aside[i % 64])); i++; }
    atomic_store(&g.aside_out, i);
}

bool dj_is_open(void) { return atomic_load(&g.open); }

void dj_open(void) {
    if (atomic_load(&g.open)) return;
    mach_timebase_info(&base);
    sinc_make();
    for (int i = 0; i < GRAIN; i++) hann[i] = 0.5f - 0.5f * cosf((float)M_PI * (float)i / GRAIN);
    for (int i = 0; i < 2; i++) {
        struct deck *d = &g.deck[i];
        memset(d, 0, sizeof *d);
        d->pad = -1; d->lean = d->tail = 1; d->loud = d->bass = d->volume = d->trim = d->eq[0] = d->eq[1] = d->eq[2] = 1; d->tempo_now = 1;
        for (int k = 0; k < DJ_PADS; k++) d->pad_from[k] = -1;
        atomic_store(&d->w_tempo, 1); atomic_store(&d->w_volume, 1); atomic_store(&d->w_keylock, true);
        atomic_store(&d->w_trim, 0.5f); atomic_store(&d->w_low, 0.5f); atomic_store(&d->w_mid, 0.5f); atomic_store(&d->w_high, 0.5f); atomic_store(&d->w_filter, 0.5f);
        atomic_store(&d->s_tempo, 1); atomic_store(&d->s_pad, -1);
        cross_set(&d->low_lp, 250); cross_set(&d->low_hp, 250); cross_set(&d->high_lp, 2500); cross_set(&d->high_hp, 2500); cross_set(&d->fix_lp, 2500); cross_set(&d->fix_hp, 2500);
        band_set(&d->sweep, 1000, 0.9f);
    }
    atomic_store(&g.cross, 0); atomic_store(&g.phones, 0.7f); atomic_store(&g.blend, 0); atomic_store(&g.split, false);
    atomic_store(&g.curve, SMOOTH); atomic_store(&g.hold, false); atomic_store(&g.s_heard, 0); atomic_store(&g.s_waits, false);
    g.cross_now = g.cross_mid = 0; g.glides = false; g.bend[0] = 1; g.bend[1] = g.bend[2] = 0; g.fade_left = 0; g.volume = 0; g.squash = 0; g.level = 0;
    memset(g.look, 0, sizeof g.look);
    atomic_store(&g.wish_out, atomic_load(&g.wish_in));
    atomic_store(&g.open, true);
}

void dj_close(void) {
    if (!atomic_load(&g.open)) return;
    atomic_store(&g.open, false);
    while (atomic_load(&g.inside)) usleep(200);
    dj_pointer_free();
    os_unfair_lock_lock(&g.tapes);
    for (int i = 0; i < 2; i++) { tape_drop(g.on[i]); g.on[i] = NULL; g.taken[i] = false; }
    os_unfair_lock_unlock(&g.tapes);
    // The callback is out for good: what it held, and wished for, goes too.
    for (uint32_t i = atomic_load(&g.wish_out); i != atomic_load(&g.wish_in); i++) if (g.wishes[i % WISHES].op == W_TAPE) tape_drop(g.wishes[i % WISHES].tape);
    atomic_store(&g.wish_out, atomic_load(&g.wish_in));
    for (int i = 0; i < 2; i++) {
        struct deck *d = &g.deck[i];
        tape_drop(d->now.tape); tape_drop(d->ghost.tape);
        d->now.tape = d->ghost.tape = NULL; d->ghost_left = 0;
        atomic_store(&d->s_flags, 0);
    }
    memset(g.look, 0, sizeof g.look);
    dj_tidy();
}

uint64_t dj_guest(void) { return (uint64_t)(uintptr_t)dj_render; }

void dj_render_test(uint64_t none, float *out, size_t samples) {
    static uint64_t at = 1000000000;
    (void)none;
    memset(out, 0, samples * 4);
    for (size_t i = 0; i < samples / 2; i += 512) { uint32_t n = samples / 2 - i < 512 ? (uint32_t)(samples / 2 - i) : 512; dj_render(NULL, out + 2 * i, n, at, 1); at += (uint64_t)n * 1000000000 / DJ_RATE; }
}
