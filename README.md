# Opus Play

A Spotify player for the Mac. It plays your Spotify library and the songs on your Mac, and turns into a full-window visualizer, or into two DJ decks.

It is written in [Blood](https://blood-lang.org), including the Spotify connection and the Ogg Vorbis decoder. The parts only macOS offers (sound output, Keychain, media keys) are C and Objective-C.

Opus Play is a fork of [Bloodify](https://github.com/awesamarth/bloodify) by Awesamarth. It adds music videos with lyrics, a small player, a DJ mode, and [a window of its own](app/bloodify/opus/README.md).

![Home](docs/home.jpg)

> **Unofficial.** Opus Play is not made by, for or with Spotify. It talks to Spotify the way its own apps do, not through a public interface for players. That may break Spotify's terms, it can stop working any day, and what Spotify does with an account that uses it is up to them. Use it at your own risk.

## The window

What you keep is light, what you hear is dark. The page is for your records; the panel at the right and the bar at the bottom take the colour of the record that plays. By night the page is dark too: the moon at the top left (**⇧⌘L**) turns it, or Settings has it follow the Mac.

![The library: every record as one line, in the order it came](docs/library.jpg)

- **A song is its line**: how loud it is from beginning to end, drawn from the sound itself the first time all of it is here. Press anywhere in it to go there.
- **Home** shows the records of your week, each as large as you heard it long, and where you stopped. Opus Play counts that on your Mac, from the first day you use it, and tells nobody.
- **Library** is your records as one line, in the order they came to you. Pull them larger or smaller, down to names alone.
- **New to you** brings one song at a time: **K** keeps it, **X** passes it on.
- **Song, Words, Next and Sound**, the four signs in the bar, open the panel.
- **Sound** is the equalizer: pull the curve by bass, mids and treble, or draw over its ten bands. Keep it under a name, one for each pair of headphones or each room, and hold *Hold to compare* to hear the song without it. Below stands how the song reaches your ears: what is sent, what changes it, and where it goes.
- **Devices**, beside the volume, moves the music to a phone, a speaker or another computer that Spotify knows, and back to this Mac.

![By night, with the equalizer open](docs/night.jpg)

## Music videos

**Song | Video** in the panel shows the official music video in the place of the cover, or over the whole window (**F**). It finds and lines up the video by itself, without an API key. The lyrics follow the video too: below it, or over it like subtitles. This is still an experiment: [how it works, and what it cannot do](app/bloodify/video/README.md).

## DJ mode

Press *DJ* in the bar, or **⌘D**, and the bar rises: two songs on one line, and where they meet. Nothing of it shows before. **D** makes the two decks large, and small again. *Exit DJ mode* at the right of them, or **Esc**, closes it. What plays goes over to them without a gap, and goes on in the player when you leave. It is all inside Opus Play: no other DJ software is needed.

![The two decks, a playlist with what goes with the song that plays, and what comes next](docs/dj-mix.jpg)

**Drag a song onto deck A or B**, from your playlists, liked songs, the queue, the search or your cuts. A is the left half of the window, B the right one. On a deck that plays, the new song takes over as soon as it is here. Of an album or playlist the first song goes on the deck and, in Mix, the others follow.

- **Mix**, for a party. The next song of the queue lies ready on the other deck, unless you put one there. **N** mixes it in on the beat, with the bass swapped halfway, and at the same tempo if the two are close enough. With *Mix by itself* that happens by itself near the end of each song.
- **The crossfader.** Move it away from the deck that plays, and the other one comes in on the beat, at the same tempo. It goes only where your hand goes: stop halfway and both play, take it back and the first song is alone again. At the far end the old song stops and the queue goes on. You can also take it out of a mix that runs by itself. Three curves: smooth, straight, and sharp for cuts. With *The fader starts the song* off it starts nothing.
- **Your songs, below.** Every list shows artist, album, BPM, key, date added and time. Press a column to sort by it. A BPM or key in white goes well with what plays. The playlists on the left can be sorted too, or dragged into your own order.
- **Next** stands at the right, with the BPM and key of each song. Drag songs into it and within it, remove them, shuffle the rest, or clear it.
- **Sample**, for listening closely. Pull over the wave to mark a piece, loop it, or chop it onto eight pads. Play it higher or lower without changing its speed, or faster and slower without changing its pitch. *Keep cut* remembers the song and the place, not the sound.
- **Scratch.** The record can be held, turned and scratched, with the mouse or a controller.
- **MIDI controllers** work when they are plugged in. The layout of Pioneer DJ's small ones (DDJ-200, 400, FLX4) is built in. Any other one learns: press a name, then move the part that should do it. So far this has been tried with a pretended controller only, not with a real one.
- **Headphones.** Hear the next song first, on a second output or on one ear.

| In DJ mode | |
| --- | --- |
| S | Mix, or Sample |
| N | mix the next song in |
| , . | the crossfader towards A, towards B |
| Q | show or hide what comes next |
| L | loop four beats, or the marked piece |
| [ ] | the loop half as long, twice as long |
| I O | the piece begins here, ends here |
| C | chop it onto the pads |
| 1 to 8 | the pads |
| K | keep the piece as a cut |
| ↑ ↓ Return | choose a song below, and set it next or sample it |
| D | the decks large, or small |
| Esc | exit DJ mode |

### Good to know

- **With Soloist**, DJ mode needs System Audio Recording, because the decks play what Opus Play hears of it. It asks the first time.
- **Mixes of Spotify's songs can be short.** Spotify sends one song at a time, and Soloist no faster than it plays. So the next song begins about a second after you ask for it, and the two overlap only as long as the old one still has sound in hand: a moment early in a song, a few seconds later on. 8, 16 or 32 beats is the most a mix takes. Songs from your Mac are there as a whole, and mix at full length.
- **BPM and key come from Spotify.** For your own files Opus Play finds the BPM itself, but not the key. Where nobody knows, there is a dash.
- **Nothing is recorded.** The decks keep about a minute and a half of each of Spotify's songs in memory, never on the disk, and it is gone when you leave.

## What you need

- A Mac with Apple silicon (M1 or later). It does not run on Intel Macs.
- macOS 15 or later. It has only been tried on macOS 27.
- Spotify Premium for Spotify's songs. Songs on your Mac play without an account.

### Some accounts cannot play

Spotify is closing the way Opus Play gets songs, account by account. Every player built on librespot has [the same problem](https://github.com/librespot-org/librespot/issues/1649). On an account it has reached, you can sign in and see your library, but Spotify's songs don't play, even with Premium. It isn't a ban, and Spotify's own apps keep working.

Opus Play finds out as you sign in, says so, and offers another way: **Settings › Soloist**. Songs then play through [Spotify Soloist](https://developer.spotify.com/documentation/soloist), a small helper from Spotify that runs in the background, while you stay in Opus Play. You set it up once:

1. Make a free key on [Spotify's page](https://developer.spotify.com/dashboard/soloist) and copy it. Opus Play takes it from the clipboard as you come back, or you paste it. It stays in your Keychain.
2. Opus Play downloads Soloist from Spotify.
3. Choose "Opus Play on …", with the name of your Mac, once among the devices in Spotify, in the app or the web player.
4. Allow System Audio Recording, if you want the visualizers, the equalizer and the [DJ mode](#dj-mode). Only Soloist is heard, and nothing is recorded.

It needs Premium, takes some more memory, and Spotify may refuse single accounts there too.

## Install

There is no download of Opus Play yet: you [build it yourself](#build-it), which takes one command. Then:

1. Open `out/Opus Play.app`, or drag it to Applications first.
2. Click **Sign in with Spotify**. The sign-in happens in your browser, on Spotify's own page.

macOS lets only the build that saved the sign-in read it, so after each new build it asks for the Keychain again. With a free Apple Development certificate it stops asking: make one in **Xcode › Settings › Accounts › Manage Certificates**, build again, and choose **Always Allow** one last time. [sign.sh](sign.sh) tells more.

The [releases of Bloodify](https://github.com/awesamarth/bloodify/releases/latest) are the original app, without what Opus Play adds.

## What it does

![A playlist](docs/playlist.jpg)

- Your playlists and folders, Liked Songs, albums, artists and podcasts; Made for you
- Search from every page, with results as you type, narrowed to songs, artists, albums, playlists or podcasts; a Spotify link put there opens its page
- Make, rename, reorder and delete playlists; add and remove songs; drag and drop; undo with ⌘Z
- Sort a list by its column titles, and find in it
- A queue you can reorder, repeat, song radio; shuffle for what plays, or set for a single playlist or album
- Lyrics that follow the song, when Spotify has them; scroll through them, click a line to go there
- A mini player that stays above other windows, as small or as large as you pull it: the cover with its song, only the cover, or the video
- A ten-band equalizer with presets and your own profiles
- Songs from folders on your Mac: MP3, AAC, ALAC, FLAC, WAV, AIFF
- Media keys and Now Playing in Control Center
- Five visuals that follow the music, and your own: each is one small text file. They contain fast, flashing light

On another device the equalizer, the visualizers and DJ mode rest: they work with what plays on this Mac. It has no offline downloads. Songs you heard are kept on the disk as Spotify sent them, at most 500 MB, but playing them still needs a connection.

![The visualizer](docs/visualizer.jpg)

![Lyrics](docs/lyrics.jpg)

The library in these pictures is made up.

## Keys

| | |
| --- | --- |
| Space | play and pause |
| ⌘ ← ⌘ → | the song before, the next song |
| ← → | 5 seconds back, 5 on |
| ⌘ ↑ ⌘ ↓ | louder, quieter |
| ⌘ K | every command, every playlist |
| ⌘ L or / | search |
| ⌘ F | find in this list |
| V | the visualizer, and back |
| D | raise the bar, then the decks; they have [keys of their own](#dj-mode) |
| P L Q E | song, words, next, sound |
| F | the video on the whole window |
| K X | on New to you: keep, pass |
| S R M | shuffle, repeat, mute |
| ⇧ ⌘ M | the mini player, and back |
| A | add the song to a playlist |
| ⌘ N | new playlist |
| ⌘ [ ⌘ ] | back, forward; the side buttons of a mouse too |
| ⌘ Z ⇧ ⌘ Z | undo, redo |
| ⌘ 1 ⌘ 3 ⌘ 4 | Home, Liked Songs, On This Mac |
| ⌘ + ⌘ − ⌘ 0 | larger, smaller, as it was |
| ⌃ ⌘ F | full screen |
| ? | all keys |

## What is kept, and where

Inside, some things keep the old name, Bloodify, so that an older sign-in and settings are found again.

- The sign-in is in your Keychain, as "Bloodify". Your password never reaches the app.
- Settings, your library's last state, and the DJ mode's cuts and what a controller learned: `~/Library/Application Support/Bloodify`
- Covers and heard songs: `~/Library/Caches/Bloodify`

Video mode, once you turn it on, asks YouTube, SponsorBlock and at times Wikidata, and keeps the matches in `videos.json` beside the settings. [What it tells them](app/bloodify/video/README.md#what-leaves-the-mac).

To remove everything: sign out in Settings, delete the app and those two folders.

## Numbers

Measured on a MacBook Air with an M4 and macOS 27, in a real window that lay hidden behind the desktop, against a pretended Spotify on the same Mac.

| | |
| --- | --- |
| Start until the window is there | 0.1 to 0.2 s |
| Processor while playing, without the visualizer | about 1 % of one core |
| Scrolling 10,000 songs at 120 pictures a second | about a third of one core |
| Sorting 10,000 songs | under 5 ms |
| Memory, window of 1662 × 961 on a screen with one pixel to a point | 50 to 60 MB |
| Memory on a Retina screen, window of 1430 × 860 | about 75 MB |
| Size of the app | 8 MB |

The visualizer needs more of everything; how much depends on the visual and the size of the window.

## Build it

You need Xcode and Blood 0.0.23 ([how to install Blood](https://blood-lang.org)).

    app/bloodify/build.sh          # makes out/Opus Play.app
    app/bloodify/release.sh        # packs it into out/release

[app/bloodify](app/bloodify/README.md) tells how the app is put together. The parts are packages of their own: [librespot](librespot/README.md) (Spotify), [vorbis](vorbis/README.md) (the decoder), [sound](sound/README.md) (speaker, equalizer, files on the Mac), [dj](dj/README.md) (the two decks) and [visuals](visuals/README.md).

## Licence and thanks

MIT, see [LICENSE](LICENSE). Opus Play is built on [Bloodify](https://github.com/awesamarth/bloodify) by Awesamarth and those who helped with it. The Spotify part is a rewrite of [librespot](https://github.com/librespot-org/librespot) and learned from [Spotifast](https://github.com/crmne/spotifast), [Psst](https://github.com/jpochyla/psst) and [SpotifyScraper](https://github.com/AliAkhtari78/SpotifyScraper). [NOTICE](NOTICE) names everything it is built from.

Spotify is a trademark of Spotify AB.
