// What Blood calls in this folder. All of it is `extern service` in files.blood and speaker.blood.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define SM_NO_ENTRY 1

#ifndef REALTIME
#define REALTIME
#endif

struct sm_file;
struct sm_file_info {
    uint64_t frames; // of ours, at 44.1 kHz
    double rate;     // of the file
    uint32_t channels;
    uint32_t format; // Core Audio's four letters
    uint32_t bits;   // per sample, 0 when the format has none
    uint32_t bit_rate;
};

int32_t sm_file_open(const uint8_t *path, size_t len, struct sm_file_info *info, struct sm_file **out);
void sm_file_close(struct sm_file *f);
int64_t sm_file_read(struct sm_file *f, float *out, size_t samples); // frames, 0 at the end, or minus an error
int32_t sm_file_seek(struct sm_file *f, uint64_t frame);

struct sm_speaker;
struct sm_speaker_state {
    uint64_t heard;   // frames that have sounded since the last flush
    uint64_t queued;  // frames waiting in the ring
    uint64_t underruns, missing; // times the ring ran dry, and the frames of silence that made
    uint64_t latency_ns;
    int32_t error; // why it couldn't start, or 0
    bool playing, unplugged;
};

struct sm_speaker *sm_speaker_new(uint64_t room); // a ring for that many frames, and no device
int32_t sm_speaker_connect(struct sm_speaker *s); // to the default device; silent until `play`
void sm_speaker_free(struct sm_speaker *s);
uint64_t sm_speaker_write(struct sm_speaker *s, const float *samples, size_t count); // frames taken
void sm_speaker_play(struct sm_speaker *s, bool on);
void sm_speaker_flush(struct sm_speaker *s);
void sm_speaker_finish(struct sm_speaker *s);
void sm_speaker_volume(struct sm_speaker *s, float volume);
void sm_speaker_state(struct sm_speaker *s, uint64_t now_ns, struct sm_speaker_state *out); // 0: this moment
// The callback's work without a device, for tests: `at` is when the first frame would reach it.
void sm_speaker_pull(struct sm_speaker *s, float *out, size_t samples, uint64_t at_ns);
void sm_speaker_unplug(struct sm_speaker *s);
// Somebody else's sound on top, called in the callback; `volume` is the speaker's. It has to be as careful as `render`.
typedef void (*sm_guest)(void *none, float *out, uint32_t frames, uint64_t at_ns, float volume) REALTIME;
void sm_speaker_guest(struct sm_speaker *s, uint64_t guest);
void sm_speaker_own(struct sm_speaker *s); // what is written to it is never lent
void sm_speaker_lend(struct sm_speaker *s, uint64_t ticket, uint64_t frame); // `frame` of the song is heard now

// lend.c: what is written to any speaker, for somebody else
enum { SM_NOTE_FROM = 1, SM_NOTE_ABOUT, SM_NOTE_ARRIVED, SM_NOTE_OVER, SM_NOTE_HERE };
struct sm_note { uint64_t ticket, frame; int32_t what; }; // what 0: none
void sm_lend(bool on);
bool sm_lent(void);
uint64_t sm_lend_write(const float *samples, uint64_t frames, uint64_t most);
void sm_lend_note(uint64_t ticket, uint64_t frame, int32_t what);
uint64_t sm_lend_read(float *out, size_t samples, struct sm_note *note); // frames, or a note

struct sm_tap;
struct sm_tap_state {
    uint64_t waiting;  // frames taken and not read yet
    uint64_t quiet_ms; // since a sample other than 0 came, or the most there is when none ever did
    uint64_t open_ms;  // since it was opened
    int32_t error;
    bool open; // the process is there, and its sound comes to us
};

struct sm_tap *sm_tap_new(int32_t pid, bool mute); // for that process and those below it, when they come
void sm_tap_free(struct sm_tap *t); // soon: it doesn't wait
uint64_t sm_tap_read(struct sm_tap *t, float *out, size_t samples); // frames; never waits for sound
void sm_tap_state(struct sm_tap *t, struct sm_tap_state *out);
void sm_tap_put(struct sm_tap *t, const float *in, size_t samples); // the callback's work, for tests
