# Opus Play

A Spotify player for the Mac. It plays your Spotify library and the songs on your Mac, and turns into a full-window visualizer.

It is written in [Blood](https://blood-lang.org), including the Spotify connection and the Ogg Vorbis decoder. The parts only macOS offers (sound output, Keychain, media keys) are C and Objective-C.

Opus Play is a fork of [Bloodify](https://github.com/awesamarth/bloodify) by Awesamarth. It adds music videos with lyrics, a mini player, and a DJ mode.

![Home](docs/home.jpg)

> **Unofficial.** Opus Play is not made by, for or with Spotify. It talks to Spotify the way its own apps do, not through a public interface for players. That may break Spotify's terms, it can stop working any day, and what Spotify does with an account that uses it is up to them. Use it at your own risk.

## Music videos

**Song | Video** in Now Playing shows the official music video in the place of the cover, or over the whole window (**F**). It finds and lines up the video by itself, without an API key. The lyrics follow the video too: below it, or over it like subtitles. This is still an experiment: [how it works, and what it cannot do](app/bloodify/video/README.md).

## DJ mode

**D** turns the whole window into two decks, and back. What plays goes over to them without a gap, and goes on in the player when you leave.

![Mix](docs/dj-mix.jpg)

**Drag a song onto deck A or B.** A is the left half of the window and B the right one, in Mix and in Sample. It works from your liked songs, a playlist, the queue, the search and your cuts; of a whole album or playlist the first song goes on the deck and the others follow. On a deck that plays, the new song takes over as soon as it is here. Held over *Mix* or *Sample* that one opens; let go on the line of tabs, the song joins the queue. *Esc* takes it back.

![Drag](docs/dj-drag.jpg)

- **Mix**, for a party. The next song of the queue lies ready on the other deck, unless you put one there. **N** mixes it in on the beat, at the same tempo, bass swapped halfway; with *Auto mix* that happens by itself near the end of each song. Below are your playlists, liked songs, queue and the search, each song also with *Deck A*, *Deck B*, *Set next* and *Play now*; two clicks play it.
- **Sample**, for listening closely. Pull over the wave to mark a piece, loop it, chop it onto eight pads (keys 1 to 8), play it higher or lower without making it faster, or faster without making it higher. *Keep cut* remembers the song and the place, not the sound.
- The record can be held, turned and scratched, with the mouse or a controller.
- **MIDI controllers** work when they are plugged in. Pioneer DJ's small ones (DDJ-200, 400, FLX4) are known; every other one learns: press a name, move the part that should do it.
- The next song can be heard first in headphones: on a second output, or on one ear.

What the decks play is kept in memory only, about a minute and a half of each song, and is gone when you leave. Spotify sends one song at a time, and Soloist no faster than it plays: a song that you put on the other deck gets its sound when you mix it in, and begins about a second later. The two go over into each other for as long as the last one still has sound in hand: a moment soon after it began, a few seconds later on, as a deck quietly gets ahead by turning a hundredth slower. What is set as the length of a mix is the most it takes. Nothing goes round unless you loop it. Songs from your Mac are there as a whole, and mix at full length.

![Sample](docs/dj-sample.jpg)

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
4. Allow System Audio Recording, if you want the visualizers and the equalizer. Only Soloist is heard, and nothing is recorded.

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
- Search from every page, with results as you type, narrowed to songs, artists, albums, playlists or podcasts
- Make, rename, reorder and delete playlists; add and remove songs; drag and drop; undo with ⌘Z
- Sort a list by its column titles, and find in it
- A queue you can reorder, repeat, song radio; shuffle for what plays, or set for a single playlist or album
- Lyrics that follow the song, when Spotify has them; scroll through them, click a line to go there
- A mini player that stays above other windows, as small or as large as you pull it: the cover with its song, only the cover, or the video
- A ten-band equalizer with presets
- Songs from folders on your Mac: MP3, AAC, ALAC, FLAC, WAV, AIFF
- Media keys and Now Playing in Control Center
- Five visuals that follow the music, and your own: each is one small text file. They contain fast, flashing light

It does not control or play on other devices, and it has no offline downloads. Songs you heard are kept on the disk as Spotify sent them, at most 500 MB, but playing them still needs a connection.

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
| D | the DJ mode, and back; **?** there shows its own keys |
| L Q E P | lyrics, queue, equalizer, now playing |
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
- Settings and your library's last state: `~/Library/Application Support/Bloodify`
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
| Size of the app | 7 MB |

The visualizer needs more of everything; how much depends on the visual and the size of the window.

## Build it

You need Xcode and Blood 0.0.23 ([how to install Blood](https://blood-lang.org)).

    app/bloodify/build.sh          # makes out/Opus Play.app
    app/bloodify/release.sh        # packs it into out/release

[app/bloodify](app/bloodify/README.md) tells how the app is put together. The parts are packages of their own: [librespot](librespot/README.md) (Spotify), [vorbis](vorbis/README.md) (the decoder), [sound](sound/README.md) (speaker, equalizer, files on the Mac), [dj](dj/README.md) (the two decks) and [visuals](visuals/README.md).

## Licence and thanks

MIT, see [LICENSE](LICENSE). Opus Play is built on [Bloodify](https://github.com/awesamarth/bloodify) by Awesamarth and those who helped with it. The Spotify part is a rewrite of [librespot](https://github.com/librespot-org/librespot) and learned from [Spotifast](https://github.com/crmne/spotifast), [Psst](https://github.com/jpochyla/psst) and [SpotifyScraper](https://github.com/AliAkhtari78/SpotifyScraper). [NOTICE](NOTICE) names everything it is built from.

Spotify is a trademark of Spotify AB.
