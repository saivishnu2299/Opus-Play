# Opus Play's own window

Bloodify is the engine, and everything in this folder is the window that Opus Play puts on it. What you keep is light, what you hear is dark: the page is paper, and the panel and the bar have the colour of the record that plays. A song is its line, drawn from the sound itself.

Bloodify's names and folders stay as they are, so that its changes can be merged:

    git fetch upstream && git merge upstream/main

What ties this folder to Bloodify's files is small: mostly one line that asks `s.op.on` and calls a function from here. With `op.on` off, all of it is Bloodify's own window again, in our colours. Its pictures and its tests run that way.

| | |
| --- | --- |
| `state.blood` | what this window knows beside Bloodify's state, and what it keeps |
| `act.blood` | what happens: it takes a message before Bloodify does, or lets it through |
| `ink.blood` | colours, type and the small parts |
| `lines.blood` | a song's line, worked out by the player's thread |
| `heard.blood` | how long what was heard; counted on this Mac only |
| `made.blood` | Home, Library and New to you, made from the above when something changes |
| `window.blood`, `side.blood`, `page.blood`, `bits.blood`, `panel.blood`, `bar.blood`, `menus.blood` | the window and its parts |
| `light.blood`, `daylight.blood` | the switch between light and dark, and Bloodify's own surfaces by day |
| `tone.blood` | the equalizer with your own profiles |
| `cast.blood` | playing on another device that Spotify knows |
| `ears.blood` | whether macOS lets the decks hear what plays |
| `turns.blood` | in which order pictures are fetched: what shows now goes first, and a colour needs only the smallest |
| `risen.blood`, `decks.blood`, `samples.blood` | the bar risen with two songs, the two decks, the samples |
| `stage.blood`, `room.blood` | the visuals with large words, the whole video, and how much room each part gets |
| `begin.blood`, `keys.blood` | the first page; the keys and commands |
| `film.js`, `look.h`, `opus.m`, `mini.h` | the dress of the video's page and of the small player |
| `icon.swift`, `icon.icns` | the app's icon, half a record and a play sign: the program that draws it at each size, and what it drew |
| `icon.icon`, `icon.car` | the same for macOS 26 and later, with its dark, clear and tinted ones: the drawing (Icon Composer opens it), and what Xcode made of it |
| `pretend.blood`, `tests.blood` | its screens for the pictures (`op-…`), and the few tests |

## Where it keeps things

In `~/Library/Application Support/Bloodify`, beside Bloodify's files: `opus.json` (lines, colours, what was heard, where you stopped, your sound profiles).

## Looking at it

    blood run bloodify.shots.main -- OUT op-home op-mix        pictures of these screens
    app/bloodify/check.sh only ours                            the real window, with real clicks and keys
    app/bloodify/check.sh only light_and_tone                  the same for light and dark, the equalizer and the other devices
