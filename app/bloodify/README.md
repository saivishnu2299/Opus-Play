# Opus Play

The folder, the package and what lies on the Mac keep the name it had before, Bloodify.

A Spotify player for the Mac, written in Blood. It needs Spotify Premium for Spotify's songs; songs on the Mac play without.

    app/bloodify/build.sh        builds out/Opus Play.app

Then open `out/Opus Play.app`. **V** turns the window into the visualizer and back, **⌘K** finds and does everything; the other keys are under Settings.

## How it is put together

Six kinds of threads, which talk through channels only:

- the window: `state.blood` is everything it shows, `on.blood` is what happens, `draw/` draws it. It waits for nobody.
- the player (`player.blood`): a song's bytes through the decoder and the equalizer to the speaker, the next song right behind the last frame.
- the library (`spotify.blood`): the only one that talks with Spotify, over `librespot`.
- the visuals (`screen.blood`): draws on textures of its own and hands them to the window; it rests when nobody sees them.
- two workers for covers and files (`workers.blood`).
- the DJ mode's hands and desk (`dj/threads.blood`): they sleep until it is opened.

A change shows at once and is sent after. If Spotify refuses it, it is taken back here too (`model/library.blood`).

`mac/bloodify.m` is what only macOS offers: media keys and Now Playing, the menu bar, choosing a folder, moving the window, textures. `mac/mini.m` is the mini player, a window of its own that draws itself: `plan` says for every size where everything stands, and between two sizes it is all on springs.

The DJ mode is `dj/`: `booth.blood` is its state and all its decisions, `grid.blood` the tempos and beats, `songs.blood` the lists, their order and the queue below the decks, `draw.blood` and `below.blood` the window, `wires.blood` the three calls that `main.blood` makes. The sound is the package [`dj`](../../dj/README.md). While it is on, the player plays to nobody: it lends its samples (`ToPlayer.Lend`, `ToSolo.Lend`) to the decks. [What it touches outside its folder](../../dj/README.md#keeping-up-with-bloodify).

The window that Opus Play shows is [`opus/`](opus/README.md), in files of its own; `draw/` is Bloodify's, and still draws the dialogs, the settings and the command field.

How things move is said once, in `draw/move.blood`. What a thing's style moves is its place too: what stands by the window's width gets `snap_children` from its row, or it trails behind the edge.

## Where it keeps things

- `~/Library/Application Support/Bloodify`: `state.json` (where it was), `library.json` (what it showed), `videos.json` (the videos found for songs), `dj.json` (cuts, beats, what a controller learned; never sound), `Visuals` (your own `.wgsl` files)
- `~/Library/Caches/Bloodify`: covers, and songs that were heard, as Spotify sends them (at most 500 MB; Settings clears them)
- the Keychain, entry "Bloodify": the sign-in

## Tests

    app/bloodify/check.sh          everything, before a release: about five minutes
    app/bloodify/check.sh mine     and a silent look at the real Spotify, with the sign-in of this Mac
    app/bloodify/check.sh keep     after a release: its pictures are the ones to compare with

It starts the real app in a window nobody sees, with real clicks and keys, against the pretended Spotify of
`librespot/fake`, whose answers are slow and come in pieces. It fails when a start, resting, playing or rolling costs more
than the limits in `realtest/real.blood` (`Run.limits`), when memory or the search's answer do, when a page looks
different, or when the connection doesn't survive drops, refusals and lost answers.

`blood test` has few small tests, under eighty in the whole project, and is to stay like that. A new one is for what
people would lose something by, or what can't be seen from outside, and best takes another one's place.

By hand:

    blood run bloodify.shots.main -- OUT                 pictures of every screen, without a window
    blood run bloodify.fake.main -- HOME SCENE MS [PNG]  the whole app without a window or a sound

The last one has a made-up library, or talks to the pretended Spotify of `librespot/fake` (see `pretend/fake.blood`).
