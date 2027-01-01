# dj

Two decks for the DJ mode of Opus Play: songs in memory that can be looped, cut, turned by hand and mixed. Samples are
interleaved stereo `f32` at 44,100 Hz, places are frames of the song.

```blood
provide { sound.Mac, dj.Mac } {
    let speaker = sound.Speaker.open(sound.ROOM)?
    dj.open(speaker)                            // from now on the decks sound through it
    speaker.resume()
    let a = dj.Side.A
    a.tape(song_frames, 0)                      // room for a song, from this frame on
    a.put(samples)                              // as it comes
    a.take(7, 0, true)                          // the deck gets it, as number 7
    a.does(.Play { on_beat: false })
    a.does(.LoopBeats(4.0))
    a.turn(.Key, -2.0)                          // two semitones down, as fast as before
    dj.Side.B.fade_in(16.0 * beat, true, true)  // the other one comes in, and A stops
    let d = a.look()                            // where it is, for the window
}
```

- **`dj.blood`** is what a deck can do. **`feed.blood`** takes the samples that the player lends (`sound/lend`) to the
  right deck and place, and joins what comes later to what is there, by its sound where the place isn't exact.
  **`beat.blood`** finds the beat. **`midi.blood`** knows what a controller's parts mean, and learns.
- **`mac/`** is C and Objective-C only where nothing else will do: `engine.c` is the audio callback, which may not wait or
  ask for memory; `phones.c` is a second output, `midi.c` Core MIDI's messages with their times, `pointer.m` every step of
  the mouse on the record. None of them decides anything: which song goes where, when it is mixed and what a button means
  is all in Blood, here and in `app/bloodify/dj/`.

## Good to know

- A stream's tape holds 95 seconds, and forgets the oldest; a file up to 12 minutes. Nothing is written to the disk, and
  the memory is wiped as a song leaves.
- Every break (a jump, a loop's end, another song) is a crossfade of a few milliseconds, so nothing clicks.
- Tempo without pitch and pitch without tempo are stretched by the deck itself. While a hand is on the record it sounds as
  a record does: slower is lower.
- The crossfader and every other fader glide to where the hand is, within a few hundredths of a second, so steps of the mouse
  or of a controller can't be heard. Until the next song has sound the one that plays stays, wherever the crossfader is
  (`Hold`); `look` and `mix` tell both where the hand is and what is heard.
- Spotify tells where each beat of a song falls, and that is what a deck's grid is laid on (`app/bloodify/dj/grid.blood`).
  Where it doesn't, and for files, the beat is heard.
- Nothing is repeated to fill a gap. A deck whose stream has gone to the other one (`Ends`) fades with the last of its sound;
  one that has run dry waits (`thirsty`) until there is a third of a second again.
- Soloist sends a song no faster than it is played, so a deck would never get ahead of it. Alone, it turns 1 % slower until it
  has six seconds in hand, by resampling and not by stretching; what it has gained is the time for the next mix. Set faster
  than its song, it goes only as fast as its stream once that is used up.
- With Soloist the place of a song is known to about a tenth of a second. The beat is found in the sound itself, so loops
  and mixes are exact all the same; a cut that is called back can begin that much off.

## Checks

`mac/check.sh` plays the engine by itself: loops to the sample, scratches, stretches, fades; then the same with the thread and
the address sanitizer, and proves that the callback can't block. `blood test dj` is the beat, the joining and the controllers.
The whole of it runs in `app/bloodify/check.sh` (`only decks`, `only mixes`, `only party`, `only drags`): the real app, a pretended Spotify and a
controller that isn't there.

## Keeping up with Bloodify

Opus Play is a fork, and the DJ mode stays out of the way of what comes from there. It is `dj/`, `sound/lend`,
`sound/mac/lend.c`, `app/bloodify/dj/`, `pretend/dj_screens.blood` and `realtest/decks.blood`: files that Bloodify doesn't have. In
its own files are only the places where they are tied in:

| | |
| --- | --- |
| `player.blood`, `solo.blood` | `Lend`: samples and notes go to the decks instead of the speaker |
| `main.blood` | two threads, and `DjLine`'s calls once a round |
| `state.blood`, `on.blood` | `Msg.Dj`, `State.dj`, `dj_takes` before `happen`, `dj_stays` when the window changes its size, and `dj_starts` when a list begins |
| `seam.blood` | `dj.json` |
| `forget.blood` | the songs of the decks and cuts, and the open list, stay |
| `draw/window.blood`, `draw/bar.blood`, `draw/home.blood`, `palette.blood`, `mac/bloodify.m`, `mac/mac.blood` | the screen, the button, the keys, the menu |
| `sound/mac/speaker.c`, `sound/tap/tap.blood` | a guest in the callback, and the lent samples; the sound that asks macOS for its permission is never lent |

To take in what is new there:

    git fetch upstream
    git switch -c upstream-next main
    git merge upstream/main
    app/bloodify/check.sh

and into `main` when that says that all is well.
