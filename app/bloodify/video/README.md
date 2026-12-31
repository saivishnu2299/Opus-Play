# YouTube video mode on macOS

**Song | Video** at the top of Now Playing puts the song's official music video in the place of its cover. No API key, no account and nothing to set up. The song plays on while the video is looked for and lined up without sound; then the two change places. **Song** brings the song back where the video is.

This is an experiment for personal use. Spotify's [Developer Policy, section III](https://developer.spotify.com/policy) does not allow combining its content with another service's or setting recordings to pictures. The search below is the one YouTube's own page uses, not a documented interface, and YouTube's [terms](https://www.youtube.com/t/terms) do not provide for it. Settle both before giving an app with this in it to anyone.

## Using it

| | |
| --- | --- |
| **Video** / **Song** | On and off. It stays on from song to song; a song without a video plays as a song. |
| **Fill the window**, or **F** | The picture grows over the whole window, without macOS full screen. A click on the small picture does the same. |
| On the large picture | Click: pause. Double-click, **F** or **Esc**: back to the panel. The controls go when the pointer rests. |
| **Lyrics** | Open the words' panel (**L**) and the small video stays above them. Over the large picture and in the mini player the line that is sung shows as a subtitle; the speech bubble turns that off. |
| **Line up** | When the words and the video don't fit: press the line you hear, and they do. In the words' panel and on the large picture. Remembered for this song. |
| **Sync − +** | The song half a second back or on against the video. Remembered for this song. |
| **Match…** | Choose another of the videos found, paste a link, type sync points, or go back to the automatic match. |

Queue, skip, repeat, seek, volume and mute work as they do for a song. Hiding or covering the window, the visualizer and closing the panel bring the song back. The video returns with the window. In the mini player it goes on whatever the window does.

## How the video is found

1. `videos.json`, if this song had one before. Automatic matches are looked up again after 60 days, choices by hand never.
2. YouTube's search, asked as somebody who is not signed in. `match.js` ranks the answers by title, artist, channel, length and what kind of video it is. Covers, live takes, reactions and the like are left out unless the song itself is one; a lyric video comes last.
3. If the search refuses: the video that [Wikidata](https://www.wikidata.org) names for the song (P1651), checked with YouTube's oEmbed. It knows far fewer songs.

If a video may not be shown outside YouTube, the next one is tried.

## How it is kept together

Videos have openings, scenes without music, and endings. [SponsorBlock](https://sponsor.ajay.app) lists where, for many of them; from that comes a map between the song's time and the video's. A video nobody has marked is taken to begin with the song. **Line up**, **Sync** and **Match…** are for those.

Sync points are written **song=video**, in seconds: `0=15` is an opening of 15 seconds, `0=15, 90=125` has a further scene of 20 seconds at 1:30. They begin at 0 and never go backwards.

The video starts muted and unseen and runs after the song's clock: it jumps when it is behind and stands for a moment when it is ahead, until both agree. On the way back the song starts early by as much as its sound was late the last time. A window that cannot be seen is too slow for this, so there it changes at once.

## What leaves the Mac

- YouTube: the song's title and artist, and whatever its player asks for. Nothing of the Spotify account. Cookies are not kept.
- SponsorBlock: the first five digits of a hash of the video's id.
- Wikidata: title and artist, only when YouTube refuses.

`~/Library/Application Support/Bloodify/videos.json` keeps the matches, 3000 at most. Delete it to forget them.

## What it cannot do

- The search can change or refuse at any time. Then only kept matches, Wikidata and links by hand work.
- A video with another edit of the song, and no marks, runs apart from it.
- The equalizer and the visualizers do not get the video's sound.
- YouTube draws its own sign on the picture for about three seconds at the start, and may show an advertisement.

## The files

`match.js` finds, ranks and maps time; the app and the page both run it. `player.js` drives YouTube's player and lines it up. `player.html` is the picture and what lies over it. `../mac/video.m` owns the view, the requests and the file; `../mac/mini.m` is the window the view moves into as the mini player; `../video.blood` decides who plays.

~~~sh
source env.sh
node --test app/bloodify/video/video.test.js
blood test bloodify
bash app/bloodify/build.sh   # out/Opus Play.app
~~~

The tests use made-up answers and a made-up player, and ask nobody. By hand, try: on and off while playing and paused; a video with an opening; seeking in both; the next song; the large picture; hiding the window; a song without a video.

An app signed without an Apple certificate is a new program to the Keychain after every build. macOS asks once for each; **Always Allow** settles it for that build. With the free certificate from Xcode it is settled for good: see `sign.sh`.
