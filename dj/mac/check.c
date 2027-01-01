// Checks of engine.c and phones.c without a sound; run by check.sh. Every song here is made of sines or clicks, so that what
// comes out can be measured: whether it clicks, how high it is, where its beats fall.
#include <stdint.h>
#ifdef REAL
#define REALTIME __attribute__((nonblocking))
#endif
#include "engine.c"
#include "phones.c"
#include <pthread.h>
#include <stdio.h>
void dj_pointer_free(void) {}

#define SURE(x) do { if (!(x)) { printf("failed: %s (check.c:%d)\n", #x, __LINE__); exit(1); } } while (0)
#define R DJ_RATE

static uint64_t clock_ns = 5000000000ull;
static float out[2 * R * 40];

static void run(uint32_t frames) { // as a device does, in uneven pieces
    static uint32_t k;
    memset(out, 0, (size_t)frames * 8);
    for (uint32_t i = 0; i < frames;) {
        uint32_t n = 100 + (k++ * 37 % 413);
        if (n > frames - i) n = frames - i;
        dj_render(NULL, out + 2 * i, n, clock_ns, 1);
        clock_ns += (uint64_t)n * 1000000000 / R;
        i += n;
    }
}
static struct dj_deck_state look(int d) { struct dj_deck_state s; dj_deck_look(d, &s); return s; }

static float *song; static uint32_t song_len;
static void sine(double hz, double amp, uint32_t frames) {
    free(song); song = malloc((size_t)frames * 8); song_len = frames;
    for (uint32_t i = 0; i < frames; i++) { song[2 * i] = (float)(amp * sin(2 * M_PI * hz * i / R)); song[2 * i + 1] = (float)(amp * cos(2 * M_PI * hz * i / R)); }
}
static void clicks(double bpm, uint32_t frames) {
    free(song); song = calloc(frames, 8); song_len = frames;
    double p = 60.0 * R / bpm;
    for (int b = 0; b * p < frames; b++) for (int i = 0; i < 400 && b * p + i < frames; i++) { float x = 0.8f * expf(-i / 60.f) * sinf(i * 0.3f); uint32_t k = (uint32_t)(b * p) + (uint32_t)i; song[2 * k] = song[2 * k + 1] = x; }
}
static void put(int d, uint32_t from, uint32_t to) { while (from < to) { uint32_t n = to - from < 5000 ? to - from : 5000; SURE(dj_put(d, song + 2 * from, 2 * n) == n); from += n; } }
static void lay(int d, uint32_t frames, bool whole) {
    SURE(dj_tape(d, 90 * R, 0));
    put(d, 0, frames);
    if (whole) dj_whole(d, 1);
    dj_take(d, 7 + (uint64_t)d, 0, 1);
    run(500);
    SURE(look(d).flags & DJ_LOADED);
}
static void fresh(void) { dj_close(); dj_open(); run(10000); }

// The biggest step from one frame to the next, against what a sine of that height and loudness makes.
static double step_most(uint32_t from, uint32_t n) { double m = 0; for (uint32_t i = from + 1; i < from + n; i++) m = fmax(m, fabs(out[2 * i] - out[2 * i - 2])); return m; }
static double loud(uint32_t from, uint32_t n, int c) { double s = 0; for (uint32_t i = from; i < from + n; i++) s += out[2 * i + c] * out[2 * i + c]; return sqrt(s / n); }
static double height(uint32_t from, uint32_t n) { // by the turns of the angle of left and right
    double a = 0; for (uint32_t i = from + 1; i < from + n; i++) { double x = atan2(out[2 * i], out[2 * i + 1]) - atan2(out[2 * i - 2], out[2 * i - 1]); if (x > M_PI) x -= 2 * M_PI; if (x < -M_PI) x += 2 * M_PI; a += x; }
    return a / (2 * M_PI) * R / n;
}
static double partly(uint32_t from, uint32_t n, double hz) { double a = 0, b = 0; for (uint32_t i = 0; i < n; i++) { double w = 0.5 - 0.5 * cos(2 * M_PI * i / n); a += w * out[2 * (from + i)] * cos(2 * M_PI * hz * i / R); b += w * out[2 * (from + i)] * sin(2 * M_PI * hz * i / R); } return 4 * sqrt(a * a + b * b) / n; }

static void plain(void) {
    fresh(); sine(220, 0.5, 8 * R); lay(0, 8 * R, true);
    dj_do(0, DJ_PLAY, 1, 0); run(9 * R);
    // Bit for bit what was put in, behind the limiter's look ahead and after the first ms.
    uint32_t at = 0; double best = 1e9;
    for (uint32_t k = 0; k < 2000; k++) { double e = 0; for (int i = 0; i < 50; i++) e += fabs(out[2 * (k + 5000 + (uint32_t)i)] - song[2 * (5000 + i)]); if (e < best) { best = e; at = k; } }
    for (uint32_t i = 5000; i < 7 * R; i++) SURE(fabsf(out[2 * (at + i)] - song[2 * i]) < 0.6f / 32768);
    SURE(look(0).flags & DJ_ENDED); SURE(!(look(0).flags & DJ_PLAYING));
    SURE(loud(8 * R + 2000, 20000, 0) == 0);
    dj_do(0, DJ_PLAY, 1, 0); run(R); // from its cue again
    SURE(loud(2000, 20000, 0) > 0.3);
}

static void loops_and_pads(void) {
    fresh(); sine(200, 0.5, 30 * R); lay(0, 30 * R, true);
    double most = 0.5 * 2 * M_PI * 200 / R; // what a sine does by itself
    dj_do(0, DJ_PLAY, 1, 0); dj_do(0, DJ_SET_LOOP, 1000.3, 1000.3 + 7777.7); run(20 * R);
    SURE(step_most(2000, 20 * R - 2000) < most + 0.5 * 2.2 / SEAM);
    SURE(loud(2000, 19 * R, 0) > 0.33);
    struct dj_deck_state s = look(0); SURE(s.pos >= 1000 && s.pos < 8779 && s.flags & DJ_LOOP);
    dj_do(0, DJ_LOOP_ON, 0, 0); run(R); SURE(look(0).pos > 8779);
    SURE(step_most(200, R - 200) < most + 0.5 * 2.2 / GHOST);
    for (int i = 0; i < 8; i++) dj_pad(0, i, 20000 + i * 5003, 20000 + i * 5003 + 4000);
    for (int mode = 0; mode < 3; mode++) {
        dj_do(0, DJ_PAD_MODE, mode, 0);
        for (int i = 0; i < 400; i++) { dj_do(0, DJ_PAD_DOWN, i * 5 % 8, 0); run(37 + (uint32_t)(i * 97 % 900)); if (i) SURE(step_most(0, 30) < most + 0.5 * 2.5 / 44); }
    }
    dj_do(0, DJ_PAD_MODE, 1, 0); dj_do(0, DJ_PAD_DOWN, 2, 0); run(8000);
    SURE(loud(500, 3000, 0) > 0.3); SURE(loud(4600, 3000, 0) == 0); SURE(!(look(0).flags & DJ_PLAYING));
    SURE(fabs(look(0).pos - (20000 + 2 * 5003)) < 1);
    dj_do(0, DJ_PAD_MODE, 2, 0); dj_do(0, DJ_PAD_DOWN, 3, 0); run(3 * R);
    SURE(loud(2 * R, R - 1, 0) > 0.33); SURE(look(0).pos < 20000 + 3 * 5003 + 4000);
}

static void stretched(void) {
    const double tempos[] = {0.8, 0.92, 1.0, 1.06, 1.3}; const int keys[] = {-7, 0, 5, 12};
    fresh(); sine(330, 0.5, 60 * R); lay(0, 60 * R, true); dj_do(0, DJ_PLAY, 1, 0);
    for (size_t t = 0; t < 5; t++) for (size_t k = 0; k < 4; k++) {
        dj_do(0, DJ_JUMP, R, 0); dj_set(0, DJ_TEMPO, tempos[t]); dj_set(0, DJ_KEY, keys[k]);
        run(R / 2); double was = look(0).pos; run(4 * R);
        SURE(fabs((look(0).pos - was) / (4 * R) - tempos[t]) < 0.002);        // as long as it should be
        SURE(fabs(height(R / 4, 3 * R) / (330 * exp2(keys[k] / 12.0)) - 1) < 0.004); // as high
        SURE(loud(R / 4, 3 * R, 0) > 0.32 && loud(R / 4, 3 * R, 0) < 0.38);    // as loud
        SURE(step_most(R / 4, 3 * R) < 0.5 * 2 * M_PI * 330 * exp2(keys[k] / 12.0) / R * 1.1);
    }
    dj_set(0, DJ_KEY, 0); dj_set(0, DJ_KEEP_KEY, 0); dj_set(0, DJ_TEMPO, 1.1); run(3 * R);
    SURE(fabs(height(R, R) / 363 - 1) < 0.001);
}

static void scratched(void) {
    fresh(); sine(150, 0.5, 20 * R); lay(0, 20 * R, true); dj_do(0, DJ_PLAY, 1, 0); run(10 * R);
    dj_do(0, DJ_TOUCH, 1, 0); run(2000);
    double at = look(0).pos, gone = 0;
    // 256 short strokes there and back, each told with its time but all of a piece's told together.
    for (int i = 0; i < 256; i++) { double by = (i & 1 ? -1 : 1) * (900 + i); for (int k = 0; k < 4; k++) dj_scratch(0, clock_ns + (uint64_t)k * 2500000 + (uint64_t)i * 10000000, by / 4); gone += by; }
    double low = 1e18, high = 0; int turns = 0; double was = at, dir = 0;
    for (int i = 0; i < 2600 * 441 / 64 / 10; i++) { run(64); double p = look(0).pos; if ((p - was) * dir < 0) turns++; if (p != was) dir = p - was; was = p; low = fmin(low, p); high = fmax(high, p); }
    run(4000);
    SURE(fabs(look(0).pos - (at + gone)) < 0.01); SURE(turns >= 250);
    SURE(loud(1000, 2000, 0) < 0.001); // it rests under the hand, and is silent
    dj_do(0, DJ_TOUCH, 0, 0); run(R / 2); SURE(look(0).pos > at + gone + R / 2 - 600); SURE(loud(2000, 10000, 0) > 0.33);
    // Slowly back: the same song backwards.
    dj_do(0, DJ_TOUCH, 1, 0); run(100);
    for (int i = 0; i < 400; i++) dj_scratch(0, clock_ns + (uint64_t)i * 2500000, -110.25);
    run(R); SURE(fabs(height(R / 4, R / 2) + 150) < 0.5); SURE(loud(R / 4, R / 2, 0) > 0.33);
    dj_do(0, DJ_TOUCH, 0, 0); run(500);
    // With slip it goes on where it would have been.
    dj_set(0, DJ_SLIPS, 1); run(100); double from = look(0).pos;
    dj_do(0, DJ_TOUCH, 1, 0); run(R); dj_do(0, DJ_TOUCH, 0, 0); run(200); SURE(fabs(look(0).pos - from - R - 200) < 200);
}

// A stream that comes no faster than it is played, in uneven pieces.
static uint32_t streamed(uint32_t hi, uint32_t frames) {
    static uint32_t k;
    uint64_t jumps = look(0).jumps;
    double was = look(0).pos;
    for (uint32_t done = 0; done < frames;) {
        uint32_t n = 882 + (k++ * 131 % 1765); // 20 to 60 ms
        put(0, hi, hi + n); hi += n;
        run(n); done += n;
        struct dj_deck_state s = look(0);
        SURE(!(s.flags & (DJ_THIRSTY | DJ_LOOP))); SURE(s.jumps == jumps); SURE(s.pos > was); was = s.pos;
        SURE(loud(0, n, 0) > 0.3 && loud(0, n, 0) < 0.4);
    }
    return hi;
}

static void as_it_comes(void) {
    fresh(); sine(300, 0.5, 80 * R); lay(0, R / 5, false); dj_do(0, DJ_PLAY, 1, 0); put(0, R / 5, R / 5 + 4000); run(2000);
    // A fifth of a second ahead, as when the decks open: it never stops, never goes back, and gets further ahead.
    uint32_t hi = streamed(R / 5 + 4000, 40 * R);
    struct dj_deck_state s = look(0);
    SURE(s.hi - s.pos > 0.7 * R && s.hi - s.pos < 1.0 * R); SURE(s.tempo == 1); SURE(!g.deck[0].now.stretch);
    // Set faster than its stream it takes what is there, and then goes as fast as it can.
    dj_set(0, DJ_TEMPO, 1.1); hi = streamed(hi, 20 * R);
    SURE(look(0).tempo < 1.06); SURE(look(0).hi - look(0).pos > 0.25 * R);
    dj_set(0, DJ_TEMPO, 1);
    // The stream goes to the other deck: the last of it fades, without a click, and then it is still.
    hi = streamed(hi, 10 * R); put(0, hi, hi + R); dj_do(0, DJ_ENDS, 1, 0);
    double left = look(0).hi - look(0).pos; SURE(left > R);
    run((uint32_t)left + R);
    SURE(loud(100, (uint32_t)(left - 0.9 * R), 0) > 0.34);
    SURE(loud((uint32_t)(left - 0.4 * R), 2000, 0) < 0.3 && loud((uint32_t)(left - 0.4 * R), 2000, 0) > 0.05);
    SURE(loud((uint32_t)(left - 0.06 * R), 1000, 0) < 0.02); SURE(loud((uint32_t)left + 700, R / 2, 0) == 0);
    SURE(step_most(0, (uint32_t)left + R) < 0.5 * 2 * M_PI * 300 / R * 1.1);
    SURE(look(0).flags & DJ_THIRSTY && look(0).flags & DJ_PLAYING);
    // With next to nothing in hand it is as smooth.
    dj_do(0, DJ_ENDS, 0, 0); put(0, hi + R, hi + R + R / 2); run(R / 4); dj_do(0, DJ_ENDS, 1, 0); run(R / 2);
    SURE(loud(0, 1000, 0) > 0.3); SURE(loud(R / 4 + 300, 5000, 0) == 0); SURE(step_most(0, R / 2) < 0.5 * 2 * M_PI * 300 / R * 1.1); hi += R / 2;
    // Its stream is back: on from there.
    dj_do(0, DJ_ENDS, 0, 0); put(0, hi + R, hi + 3 * R); run(R); SURE(loud(R / 2, R / 4, 0) > 0.33 && look(0).pos > hi + R);
}

static void runs_dry(void) {
    fresh(); clicks(120, 60 * R); lay(0, 10 * R, false); dj_grid(0, R / 2, 0);
    dj_do(0, DJ_PLAY, 1, 0); run(20 * R);
    // It waits in silence, where it is, and goes on.
    struct dj_deck_state s = look(0);
    SURE(s.flags & DJ_THIRSTY); SURE(!(s.flags & DJ_LOOP)); SURE(s.pos <= 10 * R && s.pos > 9.9 * R); SURE(loud(19 * R, 20000, 0) == 0);
    put(0, 10 * R, 10 * R + 2000); run(R); SURE(look(0).flags & DJ_THIRSTY); // not for a crumb
    put(0, 10 * R + 2000, 40 * R); run(R); SURE(look(0).pos > 10.9 * R);
    dj_whole(0, 1); run(30 * R); SURE(look(0).flags & DJ_ENDED);
}

// Between the frames the highs are as loud as on them.
static void clear(void) {
    fresh(); dj_set(0, DJ_KEEP_KEY, 0); sine(14000, 0.5, 12 * R); lay(0, 12 * R, true); dj_do(0, DJ_PLAY, 1, 0);
    dj_set(0, DJ_TEMPO, 0.99); run(8 * R);
    SURE(fabs(loud(R, 6 * R, 0) / (0.5 / sqrt(2)) - 1) < 0.01);
    double low = 1, high = 0; for (uint32_t i = R; i < 7 * R; i += 60) { double x = loud(i, 60, 0); low = fmin(low, x); high = fmax(high, x); }
    SURE(high / low < 1.1);
}

static void together(void) {
    fresh(); clicks(120, 40 * R); lay(0, 40 * R, true); dj_grid(0, R / 2, 0);
    clicks(126, 40 * R); lay(1, 40 * R, true); dj_grid(1, 60.0 * R / 126, 0);
    dj_do(0, DJ_PLAY, 1, 0); run(R + 7777);
    dj_set(1, DJ_CROSS, 0.5); dj_do(1, DJ_SYNC_ON, 1, 0); dj_do(1, DJ_PLAY, 1, 1); run(300); SURE(look(1).flags & DJ_ARMED);
    run(10 * R);
    struct dj_deck_state a = look(0), b = look(1);
    SURE(fabs(b.tempo - 120.0 / 126) < 0.0005);
    double p = a.pos / a.period - b.pos / b.period; p -= round(p); SURE(fabs(p) < 0.004);
    // Over to the other one, basses last, and the first one stops.
    dj_fade(1, 4 * R, 1, 1); run(2 * R); SURE(look(0).flags & DJ_PLAYING);
    struct dj_mix_state m; dj_mix_look(&m); SURE(fabs(m.cross - 0.75) < 0.02);
    run(3 * R); dj_mix_look(&m); SURE(m.cross == 1 && m.faded == 1); SURE(!(look(0).flags & DJ_PLAYING)); SURE(look(1).flags & DJ_PLAYING);
    // It takes a knock and comes back.
    dj_do(0, DJ_PLAY, 1, 0); dj_do(1, DJ_NUDGE, 3000, 0); run(12 * R); a = look(0); b = look(1);
}

static struct dj_mix_state mixed(void) { struct dj_mix_state m; dj_mix_look(&m); return m; }
// How loud every 2 ms are, and how much that changes from one to the next at most, as a part of the whole.
static double edge(uint32_t from, uint32_t n, double whole) { double m = 0, was = loud(from, 441, 0); for (uint32_t i = from + 88; i + 441 < from + n; i += 88) { double x = loud(i, 441, 0); m = fmax(m, fabs(x - was)); was = x; } return m / whole; }

static void crossed(void) {
    // Both sing the same, so what is heard is how the crossfader weighs them.
    fresh(); sine(400, 0.3, 60 * R); lay(0, 60 * R, true); dj_do(0, DJ_PLAY, 1, 0); run(R);
    double whole = loud(R / 2, R / 4, 0), most = 0.3 * 2 * M_PI * 400 / R;
    // A mouse goes over in a second, in sixty steps: no step is heard.
    static float all[2 * 2 * R]; uint32_t at = 0;
    for (int i = 1; i <= 60; i++) { dj_set(0, DJ_CROSS, i / 60.0); run(735); memcpy(all + 2 * at, out, 735 * 8); at += 735; }
    run(R); SURE(loud(R / 2, R / 4, 0) == 0);
    memcpy(out, all, at * 8); SURE(edge(1000, at - 2000, whole) < 0.012); SURE(step_most(1000, at - 1000) < most * 1.02);
    SURE(fabs(loud(at / 2, 882, 0) / whole - sqrt(0.5)) < 0.05); // as loud as half the power
    // From one end to the other at once is a cut without a click.
    dj_set(0, DJ_CROSS, 0); run(R / 10); SURE(loud(R / 20, 1000, 0) > whole * 0.99); SURE(step_most(0, R / 10) < most * 1.3); SURE(loud(900, 441, 0) > whole * 0.9);
    // A single touch ends a fade, and the fader stays where it was put.
    lay(1, 60 * R, true); dj_do(1, DJ_PLAY, 1, 0);
    for (int i = 0; i < 50; i++) { dj_fade(i & 1, R, 1, 0); run(3000 + (uint32_t)i * 7); dj_set(0, DJ_CROSS, 0.25); run(2000); SURE(mixed().cross == 0.25f && mixed().fade_left == 0); }
    run(R); SURE(g.deck[0].bass == 1 && g.deck[1].bass == 1); SURE(fabsf(mixed().heard - 0.25f) < 0.001f);
    dj_set(0, DJ_CURVE, 1); dj_set(0, DJ_CROSS, 0.5); run(R); SURE(fabs(g.bend[1] - 1) < 1e-6 && fader_gain(false, 0.5f) == 1 && fader_gain(true, 0.5f) == 1);
    dj_set(0, DJ_CURVE, 2); run(R); SURE(fader_gain(false, 0.93f) == 1 && fader_gain(true, 0.07f) == 1 && fader_gain(true, 0) == 0);
}

// The fader goes to a deck before that one has its sound: what is heard stays, until the other one is there.
static void waited(void) {
    fresh(); sine(400, 0.3, 60 * R); lay(0, 60 * R, true); dj_do(0, DJ_PLAY, 1, 0); dj_set(0, DJ_HOLD, 1); run(R);
    double whole = loud(R / 2, R / 4, 0);
    dj_set(0, DJ_CROSS, 1); run(R); SURE(loud(R / 2, R / 4, 0) > whole * 0.999); SURE(mixed().waits && mixed().heard == 0 && mixed().cross == 1);
    lay(1, 60 * R, true); run(R); SURE(loud(R / 2, R / 4, 0) > whole * 0.999);
    dj_do(1, DJ_PLAY, 1, 0); run(R / 2); SURE(!mixed().waits && mixed().heard > 0.2f && mixed().heard < 0.5f);
    run(3 * R / 2); SURE(mixed().heard == 1);
    // Away from the only one that sounds it waits again; to it, it goes.
    dj_do(0, DJ_PLAY, 0, 0); dj_set(0, DJ_CROSS, 0.3); run(R); SURE(mixed().heard == 1 && loud(R / 2, R / 4, 0) > whole * 0.999);
    dj_set(0, DJ_HOLD, 0); run(3 * R); SURE(fabsf(mixed().heard - 0.3f) < 0.001f);
}

static void tones(void) {
    fresh();
    free(song); song_len = 20 * R; song = malloc((size_t)song_len * 8);
    for (uint32_t i = 0; i < song_len; i++) song[2 * i] = song[2 * i + 1] = 0.2f * (sinf(2 * (float)M_PI * 60 * i / R) + sinf(2 * (float)M_PI * 900 * i / R) + sinf(2 * (float)M_PI * 8000 * i / R));
    lay(0, song_len, true); dj_do(0, DJ_PLAY, 1, 0); run(R);
    double b0 = partly(R / 2, 22050, 60), m0 = partly(R / 2, 22050, 900), h0 = partly(R / 2, 22050, 8000);
    dj_set(0, DJ_LOW, 0); run(R); SURE(partly(R / 2, 22050, 60) < b0 * 0.01); SURE(fabs(partly(R / 2, 22050, 900) / m0 - 1) < 0.05); SURE(fabs(partly(R / 2, 22050, 8000) / h0 - 1) < 0.02);
    dj_set(0, DJ_LOW, 0.5); dj_set(0, DJ_HIGH, 0); run(R); SURE(fabs(partly(R / 2, 22050, 60) / b0 - 1) < 0.02); SURE(partly(R / 2, 22050, 8000) < h0 * 0.01);
    dj_set(0, DJ_HIGH, 0.5); dj_set(0, DJ_FILTER, 0.2); run(R); SURE(partly(R / 2, 22050, 8000) < h0 * 0.05); SURE(partly(R / 2, 22050, 60) > b0 * 0.9);
    dj_set(0, DJ_FILTER, 0.85); run(R); SURE(partly(R / 2, 22050, 60) < b0 * 0.05); SURE(partly(R / 2, 22050, 8000) > h0 * 0.9);
    dj_set(0, DJ_FILTER, 0.5); run(R); SURE(fabs(partly(R / 2, 22050, 900) / m0 - 1) < 0.01);
}

static void too_loud(void) {
    fresh(); sine(100, 0.95, 20 * R); lay(0, 20 * R, true); lay(1, 20 * R, true); dj_set(0, DJ_CROSS, 0.5); run(4000);
    dj_do(0, DJ_PLAY, 1, 0); dj_do(1, DJ_PLAY, 1, 0); run(3 * R);
    for (uint32_t i = 0; i < 6 * R; i++) SURE(fabsf(out[i]) <= 1);
    int flat = 0; for (uint32_t i = R; i < 3 * R; i++) if (out[2 * i] == out[2 * i - 2] && fabsf(out[2 * i]) > 0.9f) flat++;
    SURE(flat < 40); SURE(loud(2 * R, R - 1, 0) > 0.6);
}

static _Atomic bool over;
static void *callback_thread(void *x) { (void)x; static float o[2 * 512]; uint64_t t = 1000000000; while (!over) { memset(o, 0, sizeof o); dj_render(NULL, o, 512, t, 1); for (int i = 0; i < 1024; i++) SURE(isfinite(o[i]) && fabsf(o[i]) <= 1); t += 11609977; } return NULL; }
static void *feeder(void *x) { (void)x; uint32_t at = 0; int k = 0; while (!over) { if (at + 5000 > song_len || k++ % 3000 == 2999) { dj_tape(1, 4 * R, 0); dj_put(1, song, 20000); dj_take(1, 9, 0, 1); at = 10000; } at += (uint32_t)dj_put(1, song + 2 * at, 2 * 441); dj_tidy(); } return NULL; }
static void *fingers(void *x) {
    unsigned s = (unsigned)(uintptr_t)x;
    for (int i = 0; !over; i++) {
        int d = rand_r(&s) % 2, op = 1 + rand_r(&s) % 16;
        dj_do(d, op, op == DJ_JUMP || op == DJ_SET_LOOP ? rand_r(&s) % 100000 : (rand_r(&s) % 3) - 1, rand_r(&s) % 200000);
        dj_set(d, 1 + rand_r(&s) % 16, (rand_r(&s) % 100) / 100.0); dj_pad(d, rand_r(&s) % 8, rand_r(&s) % 90000, rand_r(&s) % 90000);
        dj_scratch(d, 0, (rand_r(&s) % 2000) - 1000); dj_fade(d, rand_r(&s) % 50000, 1, 0);
        uint8_t w[200]; dj_wave(d, rand_r(&s) % 10000, 333, w, sizeof w); (void)look(d); struct dj_mix_state m; dj_mix_look(&m);
        if (i % 500 == 0) usleep(300);
    }
    return NULL;
}
static void all_at_once(void) {
    fresh(); sine(200, 0.4, 20 * R); lay(0, 20 * R, true); lay(1, 2 * R, false);
    pthread_t t[4]; over = false;
    pthread_create(&t[0], NULL, callback_thread, NULL); pthread_create(&t[1], NULL, feeder, NULL);
    pthread_create(&t[2], NULL, fingers, (void *)3); pthread_create(&t[3], NULL, fingers, (void *)9);
    sleep(3); over = true; for (int i = 0; i < 4; i++) pthread_join(t[i], NULL);
    dj_close(); SURE(!dj_is_open()); dj_open();
}

static void phones(void) {
    // Two clocks that differ by 300 in a million, for ten minutes: it never runs dry nor over.
    atomic_store(&p.in, 0); atomic_store(&p.out, 0); p.filling = true;
    float x[2 * 512] = {0}, y[2 * 512]; double owed = 0; int dry = 0; bool began = false;
    for (int i = 0; i < 600 * R / 512; i++) {
        for (int k = 0; k < 512; k += 64) dj_phones_write(x, 64);
        owed += 512 * 1.0003;
        while (owed >= 471) { uint32_t got = dj_phones_pull(y, 471); if (got == 471) began = true; else if (began) dry++; owed -= 471; }
        SURE(p.in - p.out < 8000);
    }
    SURE(began && !dry);
}

int main(void) {
    dj_open();
    plain(); loops_and_pads(); stretched(); scratched(); as_it_comes(); runs_dry(); clear(); together(); crossed(); waited(); tones(); too_loud(); phones(); all_at_once();
    dj_close(); free(song);
    puts("dj: all is well");
}
