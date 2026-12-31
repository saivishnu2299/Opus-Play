# soloist

Plays through [Spotify Soloist](https://developer.spotify.com/personal/documentation/soloist), Spotify's own player without
a window, for accounts whose song keys Spotify refuses to our own player. It is a choice the person makes; until then
nothing of it exists: no file, no process, no thread.

```
let s = soloist.Soloist.new(soloist.Config { folder, cache })
s.take_key(text)?          // from https://developer.spotify.com/dashboard/soloist, kept in the Keychain
s.start()                  // after the person agreed to the download
loop: for e in s.turn() { .. }; sleep s.wait_ms()
```

`State` says what is needed: `NeedsKey`, `Fetching`, `Unpaired` (choose "Opus Play on …" once in Spotify's app on the same
network), `Ready`, `Resting`, `Failed(why)`.

A list from a certain row goes through our own session, as Soloist has no word for it:

```
s.expect(row)                                    // here
soloist.play_from(session, s.device(), row)      // on the session's thread; if it fails: s.missed(why)
.Missed(row) => the same two lines with this row
```

If Soloist starts elsewhere or not at all, `Missed` brings the songs as a plain list; if that fails too, the one song plays.

**When something does not work**: make an empty file `debug` in `folder`, switch Soloist off and on, and look at `debug.log`
beside it. It has no keys, names, titles or addresses in it.

- **The program** comes from Spotify's server only, and runs only if it bears Spotify's Developer ID signature. A build works
  for 90 days; in the last 30 a newer one is fetched while nothing plays.
- **The key** is typed into Spotify's `setup-api-key` over a terminal of its own, so it never shows in `ps`. Spotify's program
  needs its own copy (enciphered, in a folder only you can open) while it runs; it is removed when it stops. If Opus Play is
  killed outright, that copy stays until the next stop.
- **It ends with us**, also when we crash: its terminal hangs up. One that will not go is ended at the next start.
- **After five minutes without music** it is stopped, as it wakes the processor all the time. `play` starts it again.

What it can not do, for lack of a word in Spotify's interface: remove or move songs in the queue, choose the quality.
It says which quality plays.

`fake/test.sh` tests all this against a pretended Soloist, in about two minutes, without a sound or an account.
