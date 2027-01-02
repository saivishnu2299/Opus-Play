<img src="docs/icon.png" width="112" alt="Opus Play's icon: half a record in white, then a play sign in black, on blue">

# Opus Play

Opus Play is a Spotify player for the Mac, made for people who care about their records. It plays your Spotify library and the songs on your Mac. It shows the official music video when you want to watch, and it becomes two DJ decks when you want to mix.

It is a fork of [Bloodify](https://github.com/awesamarth/bloodify) by Awesamarth, a native player written from scratch in [Blood](https://blood-lang.org). Bloodify is the engine. Opus Play puts its own window on it, and adds the videos and the DJ mode.

![Home: the records of this week, each as large as it was heard long](docs/home.jpg)

> **Unofficial.** Opus Play is not made by, for or with Spotify. It talks to Spotify the way its own apps do, not through a public interface for players. That may break Spotify's terms, it can stop working any day, and what Spotify does with an account that uses it is up to them. Use it at your own risk.

**[The idea](#the-idea)** · **[A look around](#a-look-around)** · **[What you need](#what-you-need)** · **[Build and install](#build-and-install)** · **[Keys](#keys)** · **[Your data](#your-data)** · **[For developers](#for-developers)**

## The idea

A streaming app has millions of songs to offer, and it is easy to lose sight of the few hundred that are yours. Opus Play begins with those. Five thoughts shaped it, and most of what you see follows from one of them.

**What you keep is light. What you hear is dark.** Your records stand still on a light page. What plays has the colour of its cover, and that changes with every song. You can tell the two apart without reading a word. The icon says the same: half a record that stays, and half that plays.

**Everything has its place.** The list at the left, the page, the panel at the right and the bar at the bottom are where a Spotify user expects them, and they stay there. People find things by remembering where they were, so nothing moves around to make room for something new.

**A song is something you can see.** Every song is drawn as its own line, loud and quiet from beginning to end. [About a quarter of songs are skipped within five seconds](https://musicmachinery.com/2014/05/02/the-skip/), so it helps to see where one is going before you leave it.

**Your time counts, not a chart.** Home grows from what you listened to this week, not from what is popular. The counting happens on your Mac, and nobody else gets to see it.

**Large tools wait until you ask.** DJ mode is one small button until you press it, and one press on *Exit DJ mode* puts it away again.

## A look around

### Home

Home opens with the records of your week, and the longer you heard one, the larger it is. Below them is where you stopped, so that you can go on with an album halfway through. Then come the lists Spotify makes for you.

### Library

![Library: every record as one stripe, in the order it came](docs/library.jpg)

All your records on one shelf, in the order they came to you. Pull the slider to make the covers larger, or to have names alone when you know what you are looking for.

### New to you

![New to you: one song at a time](docs/new-to-you.jpg)

One new song at a time, without a feed. **K** keeps it, **X** passes it on.

### The song that plays

Four signs in the bar open the panel at the right: the song, its words, what comes next, and the sound. The words follow the song. Scroll through them, and click a line to go there.

![The words of a song, beside Home](docs/lyrics.jpg)

### Sound

![By night, with the equalizer open](docs/night.jpg)

Pull the curve at the bass, the mids or the treble, or draw across all ten bands. Save it under a name, one for each pair of headphones or each room, and press *Hold to compare* to hear the song without it. Below that you can read how the music reaches your ears: what Spotify sends, what changes it on the way, and where it comes out.

### Light and dark

The moon at the top left, or **⇧⌘L**, turns the page dark for the evening. In Settings you can have it follow the Mac instead.

### Music videos

Press **Video** in the panel, and the official music video takes the place of the cover. **F** lets it fill the window. Opus Play finds the video and lines it up with the song by itself, and the words can run below it or over it like subtitles. This part is still an experiment: [how it works, and what it can't do](app/bloodify/video/README.md).

### DJ mode

![DJ mode as it opens: two songs on one line, and the place where they meet](docs/dj-join.jpg)

Press **DJ** in the bar, or **⌘D**. The bar rises and shows two songs on one line, and the place where they meet. That is enough to mix one song into the next.

![Both decks in full, below a playlist sorted by what goes with the song](docs/dj-mix.jpg)

**D** opens both decks in full, with a crossfader, loops, an equalizer for each side, and a sampler with eight pads. What plays goes over to the decks without a gap, and goes on in the player when you leave.

Every list shows the tempo and key of its songs there, and can be sorted by what goes well with the one that plays. MIDI controllers work too. [The DJ mode in full](docs/dj-mode.md) explains all of it, with its keys and its limits.

### Visuals

![The whole window as a visual, with the words of the song over it](docs/visualizer.jpg)

**V** turns the whole window into a picture that moves with the music. There are five, and you can write your own: each is one small text file. They contain fast, flashing light.

### And the rest of a Spotify player

![A playlist](docs/playlist.jpg)

- **Your music:** playlists and folders, Liked Songs, albums, artists, podcasts
- **Search** from every page, with results as you type. A Spotify link pasted there opens its page
- **Playlists** you can make, rename, reorder and delete, with drag and drop, and undo with **⌘Z**
- **The queue**, in any order you like, with shuffle, repeat and song radio
- **Other devices:** move the music to a phone, a speaker or another computer, and back
- **The small player**, which stays above other windows: the cover with its song, the cover alone, or the video
- **Songs on your Mac:** MP3, AAC, ALAC, FLAC, WAV and AIFF, from the folders you choose
- **Media keys**, and Now Playing in Control Center

Two limits to know about: there are no offline downloads, and while the music plays on another device the equalizer, the visuals and DJ mode rest, because they work with the sound on this Mac.

The library in these pictures is made up.

## What you need

- A Mac with Apple silicon (M1 or later). Intel Macs won't do.
- macOS 15 or later. So far it has only been tried on macOS 27.
- Spotify Premium for Spotify's songs. The songs on your Mac play without any account.

### If Spotify's songs stay silent

Spotify is closing the way Opus Play gets its songs, account by account, and [every player built on librespot is affected](https://github.com/librespot-org/librespot/issues/1649). On such an account you can sign in and see your library, but the songs don't play, even with Premium. It isn't a ban, and Spotify's own apps keep working.

Opus Play notices when you sign in, tells you, and offers another way: [Spotify Soloist](https://developer.spotify.com/documentation/soloist), a small helper from Spotify that plays in the background while you stay in Opus Play. You set it up once, under **Settings › Soloist**:

1. Make a free key on [Spotify's page](https://developer.spotify.com/dashboard/soloist) and copy it. Opus Play takes it from the clipboard when you come back, or you paste it. It stays in your Keychain.
2. Opus Play downloads Soloist from Spotify.
3. In Spotify's app or web player, choose "Opus Play on …", with the name of your Mac, once among the devices.
4. Allow System Audio Recording if you want the visuals, the equalizer and DJ mode. Only Soloist is heard, and nothing is recorded.

Soloist needs Premium and takes some more memory, and Spotify may refuse single accounts there too.

## Build and install

There is no download yet, so you build it yourself. You need Xcode and [Blood](https://blood-lang.org) 0.0.23.

```bash
git clone https://github.com/saivishnu2299/Opus-Play.git
cd Opus-Play
app/bloodify/build.sh
open "out/Opus Play.app"
```

Press **Sign in**. That happens in your browser, on Spotify's own page. To keep the app, drag it from `out` to Applications.

If Opus Play is open while you build, the new one waits beside it. Close Opus Play, then run `app/bloodify/build.sh swap`.

**If macOS asks for the Keychain after every build:** it lets only the build that saved the sign-in read it. A free Apple Development certificate ends that. Make one in **Xcode › Settings › Accounts › Manage Certificates**, build again, and choose **Always Allow** one last time. [sign.sh](sign.sh) tells more.

## Keys

**⌘K** finds every command and every playlist, and **?** shows all the keys, so these few are enough to begin with:

| | |
| --- | --- |
| Space | play and pause |
| ⌘ ← ⌘ → | the song before, the next song |
| ⌘ L | search |
| P L Q E | song, words, next, sound |
| V | visuals, and back |
| ⌘ D | DJ mode, and back |

<details>
<summary><b>All the other keys</b></summary>

| | |
| --- | --- |
| ← → | 5 seconds back, 5 on |
| ⌘ ↑ ⌘ ↓ | louder, quieter |
| S R M | shuffle, repeat, mute |
| / | search, like ⌘ L |
| ⌘ F | find in this list |
| ↑ ↓ | choose a song in the list; ⌥ J opens its menu |
| A | add the song to a playlist |
| ⌘ N | new playlist |
| K X | on New to you: keep, pass |
| F | the video on the whole window |
| ⇧ ⌘ M | the small player, and back |
| ⇧ ⌘ L | light, dark |
| ⌘ [ ⌘ ] | back, forward; the side buttons of a mouse too |
| ⌘ Z ⇧ ⌘ Z | undo, redo |
| ⌘ 1 ⌘ 3 ⌘ 4 | Home, Liked Songs, On This Mac |
| ⌘ + ⌘ − ⌘ 0 | larger, smaller, as it was |
| ⌃ ⌘ F | full screen |

DJ mode has [keys of its own](docs/dj-mode.md#keys).

</details>

## Your data

Your password never reaches the app, and what you listened to is counted on your Mac only. Inside, some things still carry the name Bloodify, so that an older sign-in and settings are found again.

| What | Where |
| --- | --- |
| The sign-in | your Keychain, as "Bloodify" |
| Settings, what you heard, your sound profiles, your cuts | `~/Library/Application Support/Bloodify` |
| Covers, and heard songs as Spotify sent them (500 MB at most) | `~/Library/Caches/Bloodify` |

Videos are the one part that asks others: YouTube, SponsorBlock and at times Wikidata, and only once you turn them on. [What it tells them](app/bloodify/video/README.md#what-leaves-the-mac).

To remove everything, sign out in Settings, then delete the app and those two folders.

## For developers

Nearly all of it is [Blood](https://blood-lang.org), including the Spotify connection and the Ogg Vorbis decoder. C and Objective-C do only what macOS offers nowhere else: sound output, the Keychain, media keys. Each part is a package with a README of its own.

| | |
| --- | --- |
| [`app/bloodify`](app/bloodify/README.md) | the app: its threads, its state, its tests |
| [`app/bloodify/opus`](app/bloodify/opus/README.md) | Opus Play's window, in files of its own |
| [`app/bloodify/video`](app/bloodify/video/README.md) | finding the music videos and lining them up |
| [`dj`](dj/README.md) | the two decks |
| [`librespot`](librespot/README.md) | the connection to Spotify |
| [`soloist`](soloist/README.md) | the other way to play, through Spotify's helper |
| [`sound`](sound/README.md) | speaker, equalizer, files on the Mac |
| [`vorbis`](vorbis/README.md) | the decoder |
| [`visuals`](visuals/README.md) | the visuals, and how to write one |

### Check a change

```bash
blood test bloodify          # the small tests, under a minute
app/bloodify/check.sh        # everything, in the real app with real clicks, against a pretended Spotify
app/bloodify/release.sh      # packs the app into out/release
```

The check needs `ffmpeg` and takes about ten minutes. It compares Bloodify's own screens with the pictures of the last time, to the pixel. If they changed and should have, `app/bloodify/check.sh keep` makes the new ones the ones to compare with.

### Stay close to Bloodify

Bloodify moves fast, and Opus Play takes in what is new there. That is why our parts lie in files of their own, and why Bloodify's names and folders stay as they are. A new clone needs Bloodify as its `upstream`:

```bash
git remote add upstream https://github.com/awesamarth/bloodify.git
```

Its updates are merged on a separate branch first, and go into `main` once `check.sh` passes. [The steps](dj/README.md#keeping-up-with-bloodify).

### Numbers

Measured on a MacBook Air with an M4 and macOS 27, in a real window hidden behind the desktop, against a pretended Spotify on the same Mac.

| | |
| --- | --- |
| Start until the window is there | 0.1 to 0.2 s |
| Processor while playing, without visuals | about 1 % of one core |
| Scrolling 10,000 songs at 120 pictures a second | about a third of one core |
| Sorting 10,000 songs | under 5 ms |
| Memory, window of 1662 × 961 on a screen with one pixel to a point | 50 to 60 MB |
| Memory on a Retina screen, window of 1430 × 860 | about 75 MB |
| Size of the app | about 10 MB |

Visuals need more of everything; how much depends on the visual and the size of the window.

## Licence and thanks

MIT, see [LICENSE](LICENSE). Opus Play is built on [Bloodify](https://github.com/awesamarth/bloodify) by Awesamarth and those who helped with it; its [releases](https://github.com/awesamarth/bloodify/releases/latest) are the original app. The Spotify part is a rewrite of [librespot](https://github.com/librespot-org/librespot) and learned from [Spotifast](https://github.com/crmne/spotifast), [Psst](https://github.com/jpochyla/psst) and [SpotifyScraper](https://github.com/AliAkhtari78/SpotifyScraper). [NOTICE](NOTICE) names everything it is built from.

Spotify is a trademark of Spotify AB.
