# YouTube video mode on macOS

This experimental fork adds **Video** and **Match…** to Now Playing for a loaded Spotify song. It leaves audio active during lookup, then hands playback to a visible, standard YouTube player. Returning to **Audio** uses the latest mapped song position. Only the active player supplies its own soundtrack. Local files, podcasts and the remote panel keep their existing behavior.

**Platform constraint.** Spotify’s [Developer Policy, section III](https://developer.spotify.com/policy) prohibits combining its platform with streams or other content from a different service and synchronizing recordings to visual media. A sequential handoff does not remove the integration restriction. This is experimental source code, with no claim of platform approval. Do not distribute an integrated player without resolving that restriction. YouTube’s [developer policies](https://developers.google.com/youtube/terms/developer-policies) and [embedded player requirements](https://developers.google.com/youtube/terms/required-minimum-functionality) also apply.

## Build from this branch

Use an Apple silicon Mac, macOS 15 or later, Xcode and the Blood 0.0.23 toolchain specified by the workspace. Upstream prebuilt releases do not include this feature. From the repository root, run the following.

~~~sh
git switch feature/youtube-video-mode
source env.sh
blood test bloodify
bash app/bloodify/build.sh
open out/Bloodify.app
~~~

The build script signs the app with the upstream local signing convention. It uses the same app identifier and data folders as the original. Quit any existing Bloodify instance first. Use a separate macOS test account for isolation. Avoid the release script when testing.

## Try it

1. Play a Spotify song. Press **P** to show Now Playing if needed.
2. Choose **Video**. For automatic matching, enter your own key for [YouTube Data API v3](https://developers.google.com/youtube/v3/getting-started), restricted to that API. The key goes into macOS Keychain under “Bloodify YouTube Data API”. Alternatively, paste an HTTPS YouTube link or 11-character video ID to use a specific video without a key.
3. When a search is ambiguous, pick a version or paste a link. **Cancel** leaves normal audio playing. The first lookup takes time and the iframe can require a second click to start.
4. **Audio** switches back. Leaving Now Playing, hiding the window or starting the visualizer also returns to audio. A new song starts in audio mode. Video ending advances through the existing queue, including repeat rules.
5. To correct a match, return to audio and choose **Match…**. Replace the link or enter sync points. Clear both the link and timing with a configured key to search again. **Forget settings** removes this track's saved choice, clears the in-memory match cache and deletes the shared API key. Other explicit per-track choices remain.

Automatic search happens only on request. It sends artist and title to Google, then requests metadata for up to eight candidate IDs. No Spotify credential or local file path is sent. The app uses the Mac region as an approximate local filter. Playback availability can still vary. The visible embed contacts YouTube and its providers in a nonpersistent WebKit data store. Automatic matches live in memory for the current run. A manual match saves the video ID and timing under a per-track preference in the app's user defaults. Never commit a key or paste one in a bug report.

## Timing corrections

Use seconds in the form **song=video**. Decimal values up to three places are accepted. Blank means the same elapsed time in both versions.

| Timing field | Effect |
| --- | --- |
| Blank | Song 1:24 maps to video 1:24 |
| 0=15 | Song 1:24 maps to video 1:39 |
| 0=15, 90=125 | A 15-second intro and an extra 20-second scene at song 1:30. Song 2:07 maps to video 2:42 |

During an inserted scene the song clock holds at the cut. Points must begin at song time zero and increase without reducing the cumulative delay. Shortened edits, tempo changes and rearranged verses need a different version. Matching uses metadata and cannot infer the exact edits in a video. Keyframes, buffering, ads and the sampling interval make switching approximate. The audio equalizer does not process YouTube output.

## Verification

The portable tests use synthetic metadata, a mock player and an in-memory clock. They do not access either service. Run from the repository root with Node 20 or newer.

~~~sh
node --test app/bloodify/video/video.test.js
~~~

On macOS, run the Blood tests and build above. Check that all three assets exist under the app's Contents/Resources/Video folder. Run the normal fake-player regression checks with the prerequisites in the [app notes](../README.md). For live verification, use permitted material and a test account. Record the OS, Blood version, backend and measured differences. Check each case on native playback and Soloist.

- Enter while playing and paused. Switch repeatedly at 0:00, mid-song and near the end. Verify no double audio, no unrequested resume and no queue reset.
- Seek in both directions using the bar, keys, timed lyrics and iframe. Verify the position after returning, including during an inserted scene. Change volume, pause, and use the media keys.
- Try cancellation, rapid next/previous, repeat, sign-out, failed lookup, denied autoplay, an unavailable embed, and disconnection during playback. Late responses must never start a previous track.
- Resize the pane and window, change zoom and test Retina. Cover or hide the window and open the queue or visualizer. Verify that no detached video keeps playing.
- Inspect the network for a cold request and a cached match. Keep credentials out of URLs, diagnostics and the web page. Test **Forget settings**.

## Keep the fork current

GitHub's **Sync fork** can fast-forward the fork's main branch. It does not update the feature branch automatically. In a clean clone with origin pointing at your fork, add upstream once if absent.

~~~sh
git remote add upstream https://github.com/awesamarth/bloodify.git
git fetch --prune upstream
git switch feature/youtube-video-mode
git merge upstream/main
~~~

Review any conflicts and repeat the checks before pushing the feature branch. Never force-push or merge untested feature work into main.
