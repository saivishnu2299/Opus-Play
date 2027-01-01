// The DJ's two decks, as Blood calls them (dj.blood). All of it is about one engine: there is one pair of hands.
//
// Places are frames of the song at 44.1 kHz. Sound comes in by `dj_put` and stays in memory only: about the last minute and
// a half of a stream. It is wiped when it goes. `dj_render` runs in the speaker's callback.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifndef REALTIME
#define REALTIME
#endif

#define DJ_RATE 44100
#define DJ_PADS 8

enum dj_flag {
    DJ_LOADED = 1, DJ_PLAYING = 2, DJ_LOOP = 4, DJ_TOUCHED = 16, DJ_THIRSTY = 32, DJ_ENDED = 64, DJ_ARMED = 128,
    DJ_SYNC = 256, DJ_KEYLOCK = 512, DJ_PHONES = 1024, DJ_WHOLE = 2048, DJ_SLIP = 4096, DJ_CUEING = 8192,
};

struct dj_deck_state {
    double pos, lo, hi; // where it is, and what of the song lies in memory
    double in, out;            // the loop, also while it is off
    double cue;
    double tempo;              // as it runs, 1 is the song's own
    double period, anchor;     // frames from beat to beat, and one of the beats; 0 when nobody knows
    float wish, key;           // the tempo that was set, and semitones
    float volume, trim, low, mid, high, filter;
    float level;               // before the fader, 0 to 1
    uint32_t flags;
    int32_t pad;               // the one that sounds, or -1
    uint64_t song;             // the ticket of what lies on it
    uint64_t jumps;            // counts the times it jumped
};

struct dj_mix_state {
    double fade_left; // frames of a fade that runs, 0 for none
    float cross, level, phones, blend, squash; // squash: how much the limiter takes away, 0 to 1
    uint32_t faded;   // counts the fades that ended
    int32_t split;
    float heard;      // where the crossfader is heard; `cross` is where the hand has it
    int32_t waits;    // 1 while the two differ because the deck it goes to has no sound yet
};

// The knobs.
enum dj_knob {
    DJ_TEMPO = 1, DJ_KEY, DJ_VOLUME, DJ_TRIM, DJ_LOW, DJ_MID, DJ_HIGH, DJ_FILTER, DJ_CROSS, DJ_TO_PHONES, DJ_KEEP_KEY, DJ_SLIPS,
    DJ_PHONES_LEVEL, DJ_BLEND,
    DJ_CURVE, // of the crossfader. 0: together as loud as one, 1: both full in the middle, 2: a cut
    DJ_HOLD,  // 1: a crossfader that goes to a deck without sound waits for it
};

// Things done to a deck; `a` and `b` as said.
enum dj_op {
    DJ_PLAY = 1,   // a: 1 plays, 0 pauses, -1 the other of the two; b: 1 waits for the other deck's beat
    DJ_JUMP,       // a: the place
    DJ_SET_LOOP,   // a, b: from where to where; it starts
    DJ_LOOP_ON,    // a: 1 or 0, -1 the other
    DJ_LOOP_BEATS, // a: so many beats, from the last one on
    DJ_LOOP_BY,    // a: times as long
    DJ_CUE_DOWN, DJ_CUE_UP,
    DJ_SET_CUE,    // a: the place
    DJ_PAD_DOWN,   // a: which
    DJ_PAD_UP,
    DJ_PAD_MODE,   // a: 0 jumps there and plays on, 1 plays its piece once, 2 again and again
    DJ_TOUCH,      // a: 1 a hand lies on the record, 0 not
    DJ_SYNC_ON,    // a: 1 or 0, -1 the other
    DJ_ENDS,       // a: 1 nothing more comes for now: it fades away with the last of its sound; 0 its stream is there
    DJ_NUDGE,      // a: frames, once
};

void dj_open(void);
void dj_close(void); // wipes all
bool dj_is_open(void);
// For the speaker: what adds the decks to its sound. See `sm_speaker_guest` in sound_mac.h.
void dj_render(void *none, float *out, uint32_t frames, uint64_t at_ns, float volume) REALTIME;
void dj_render_test(uint64_t none, float *out, size_t samples); // the callback's work, for tests: on a clock that starts at 1 s
uint64_t dj_guest(void);

void dj_do(int32_t deck, int32_t op, double a, double b);
void dj_set(int32_t deck, int32_t knob, double value); // 0 to 1 with the middle where it does nothing; key in semitones; tempo as a factor
void dj_pad(int32_t deck, int32_t pad, double start, double end); // start < 0 takes it away
uint64_t dj_now(void); // the clock that the steps of a hand are told by
void dj_scratch(int32_t deck, uint64_t at_ns, double frames);     // the hand moved the record so far, at that time
void dj_fade(int32_t to, double frames, int32_t bass, int32_t stop); // goes over to that deck; bass: changes places halfway; stop: the other pauses then
void dj_deck_look(int32_t deck, struct dj_deck_state *out);
void dj_mix_look(struct dj_mix_state *out);
void dj_split(int32_t on); // both ears on one output: the room on the left, the headphones on the right

// `bytes / 2` pairs: how loud it gets in the `step` frames from `from + i * step` on, and how much of that is bass. 0, 0 where
// there is nothing in memory.
void dj_wave(int32_t deck, double from, double step, uint8_t *out, size_t bytes);

// A tape for `deck`, for at least so many frames, whose first one is the song's `at`. It is filled with `dj_put`, which
// takes as many frames as there is room for; the deck changes over to it with `dj_take`, at that place. `other`: it is
// another song, and nothing of the last one counts any more.
bool dj_tape(int32_t deck, uint64_t frames, double at);
uint64_t dj_put(int32_t deck, const float *samples, size_t count);
uint64_t dj_room(int32_t deck); // frames that `dj_put` would take now
void dj_take(int32_t deck, uint64_t song, double at, int32_t other);
void dj_whole(int32_t deck, int32_t on); // the song ends where the tape ends
void dj_eject(int32_t deck);
uint64_t dj_copy(int32_t deck, double from, float *out, size_t count); // what lies there; answers how many frames were there
uint64_t dj_onsets(int32_t deck, uint64_t from, float *out, size_t count); // how much the sound grew, a number for 256 frames
uint64_t dj_onsets_of(const float *in, size_t samples, float *out, size_t count); // the same of sound that lies on no deck
void dj_grid(int32_t deck, double period, double anchor);
uint8_t dj_pads_set(int32_t deck); // a bit for each pad with a place
void dj_tidy(void);                // frees what the callback has put aside

// midi.c: what is plugged in, and bytes from and to it
int32_t dj_midi_open(void);
void dj_midi_close(void);
int32_t dj_midi_names(uint8_t *out, size_t bytes); // a line each
uint64_t dj_midi_changes(void);                    // counts what was plugged in or out
uint32_t dj_midi_next(uint64_t *at_ns);            // the next message as status << 16 | number << 8 | value, or 0
void dj_midi_send(int32_t status, int32_t number, int32_t value);
bool dj_wait(uint64_t ns);                         // until a message comes, or so long
void dj_wake(void);

// phones.c
int32_t dj_outputs(uint8_t *out, size_t bytes);    // a line each: uid, tab, first channel, tab, name
int32_t dj_phones_open(const uint8_t *uid, size_t bytes, int32_t first);
void dj_phones_close(void);
void dj_phones_write(const float *samples, uint32_t frames) REALTIME;
uint32_t dj_phones_pull(float *out, uint32_t frames) REALTIME;
bool dj_phones_on(void) REALTIME;

// pointer.m: the mouse on the record, every step of it with its time.
void dj_pointer_open(void); // on the main thread
void dj_pointer_hold(int32_t deck, double frames_per_point); // from now until it is let go; sideways
void dj_pointer_spin(int32_t deck, double x, double y, double frames_per_turn); // the same around a point, from the window's top left
void dj_pointer_free(void);
int32_t dj_pointer_held(void);
