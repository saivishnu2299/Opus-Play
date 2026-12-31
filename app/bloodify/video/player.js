// Called only from the local top-level document. YouTube owns its entire iframe and soundtrack.
//
// The video starts without sound, unseen, while the song still plays, and runs after the song's clock until both are at the
// same place. Only then is it `ready`; `start` gives it the sound. What it tells of its place is in the song's time.
function bloodifyPlayer(YT, map, emit, clock, id) {
  'use strict';
  const LOADING = 0, READY = 1, PLAYING = 2, PAUSED = 3, ENDED = 4, SHORT = 6; // as `bl_video_poll` answers
  let phase = LOADING, state = LOADING, position = 0, over = false;
  let plan = null, song = null;                 // the scenes; what the app told last of the song's clock
  let loud = null;                              // how loud it is to be, and since when it gets there
  let asked = false, since = 0, stir = 0, calm = 0, pending = null;
  let lead = 1100, slow = 40, jumps = 0, hold = 0, held = false, offs = [], beat = 0; // what a jump and a pause cost here, as learned

  const player = new YT.Player('player', {
    width: '100%', height: '100%', videoId: id,
    playerVars: {controls: 0, disablekb: 1, fs: 0, playsinline: 1, origin: clock.origin, mute: 1, rel: 0, iv_load_policy: 3},
    events: {
      onReady: () => { player.mute(); asked = true; },
      onStateChange: change,
      onError: e => send([100, 101, 150].includes(e.data) ? -7 : -1)
    }
  });
  const timer = clock.setInterval(() => {
    swell();
    if (phase === LOADING) chase(); else if (phase !== READY && state === PLAYING && ++beat % 3 === 0) { sample(); send(state); }
  }, 20);

  function send(next) {
    if (over) return;
    state = next;
    if (next < 0 || next === ENDED || next === SHORT) { over = true; clock.clearInterval(timer); }
    emit({state, ms: Math.round(position)});
  }
  const at = () => player.getCurrentTime() * 1000;
  const here = () => Math.min(plan.total, song.on ? song.ms + clock.now() - song.at : song.ms);
  // YouTube writes what is said under every video that begins without sound. The app has the words of the song. Once is
  // enough, and more is harm: it tells of this change too.
  let bare = false;
  function plain() {
    if (bare) return;
    bare = true;
    try { player.unloadModule('captions'); } catch (_) { /* not there yet: it tells when it is */ }
  }
  // From nothing to its loudness in a quarter of a second, while the song goes.
  function swell() {
    if (!loud) return;
    const part = Math.min(1, (clock.now() - loud.since) / 250);
    player.setVolume(loud.to * part);
    if (part === 1) loud = null;
  }
  function jump(ms) { player.seekTo(Math.max(0, ms) / 1000, true); }

  // One step towards the song's place. Behind it the video jumps; ahead of it, it stands for a moment. (To let it run faster
  // or slower is no way: at every change it stops for longer than that wins.)
  function chase() {
    const t = clock.now();
    if (over || !asked || !plan || !song) return;
    if (hold) {
      if (song.on && t < hold) return;
      hold = 0; held = true; stir = t; offs = [];
      player.playVideo();
      return;
    }
    if (t < calm) return;
    const want = map.toVideo(here(), plan.pairs), whole = player.getDuration() * 1000;
    if (whole > 0 && want > (plan.end || whole) - 3000) { send(-5); return; }
    const now = player.getPlayerState();
    if (now !== 1) {
      offs = [];
      if (!since) { since = stir = t; jump(want + (song.on ? lead : 0)); player.playVideo(); }
      else if (!song.on && now === 2) {
        // Paused: the picture of this very moment, standing.
        if (Math.abs(at() - want) < 600) ready(); else { jump(want); calm = t + 300; }
      } else if (t - stir > (now === 3 ? 1500 : 2500)) {
        // It hangs now and then, with everything there.
        stir = t;
        if (now === 3) jump(want + (song.on ? lead : 0));
        player.playVideo();
      }
      return;
    }
    if (!song.on) { player.pauseVideo(); jump(want); calm = t + 200; return; }
    // Its clock is a guess for a while after every change; the middle of several looks counts.
    if (!offs.length) stir = t;
    offs.push(at() - want);
    if (t - stir < 220) return;
    const late = offs.slice(offs.length >> 1).sort((a, b) => a - b), off = late[late.length >> 1];
    offs = [];
    // The longer it takes, the less exact it has to be: a picture that is a little late is better than none.
    if (Math.abs(off) <= (t - since < 3500 ? 60 : t - since < 5000 ? 90 : t - since < 8000 ? 180 : 400)) { ready(); return; }
    if (held) { slow = Math.max(0, Math.min(1500, slow - off)); held = false; }
    else if (jumps) lead = Math.max(50, Math.min(4000, lead - off));
    if (off > slow - 20 && off < 2500) {
      player.pauseVideo();
      hold = t + Math.max(1, off - slow);
    } else {
      // Rather a little too far: standing is more exact than jumping.
      if (!jumps++) lead = 420;
      jump(want + lead + 60); stir = t; calm = t + 150;
    }
  }
  function ready() {
    phase = READY;
    position = song.on ? here() : song.ms;
    send(READY);
  }

  function sample() {
    if (over || phase === LOADING) return;
    const value = at();
    if (!Number.isFinite(value) || value < 0) return;
    if (pending !== null) {
      // Ignore the old iframe clock between a command and its acknowledgement.
      if (Math.abs(value - pending.target) > 2200) {
        if (clock.now() - pending.since > 8000) send(-1);
        return;
      }
      pending = null;
    }
    position = map.toSong(value, plan.pairs, plan.total);
    if (plan.end && value >= plan.end) { player.pauseVideo(); send(ENDED); }
  }
  function change(e) {
    if (over || phase === LOADING || phase === READY) return;
    if (e.data === 0) {
      position = map.toSong(at(), plan.pairs, plan.total);
      // An edit that is shorter than the song: the song has more to say.
      send(position < plan.total - 20000 ? SHORT : ENDED);
    } else if (e.data === 1 || e.data === 2) {
      sample();
      send(e.data === 1 ? PLAYING : PAUSED);
    }
  }

  return {
    // The scenes of this video, once they are known: {pairs, end, total}.
    plan(p) { plan = p; },
    // Where the song is, as often as the app likes to tell.
    song(ms, on) { song = {ms, on: !!on, at: clock.now()}; },
    // The song has been told to stop: the video is heard from now on.
    lift(volume) {
      if (over || phase !== READY || loud) return;
      loud = {to: volume, since: clock.now()};
      player.setVolume(0); player.unMute();
    },
    // The song is silent now: the video has taken over.
    start(play, volume) {
      if (over || phase !== READY) return;
      phase = PLAYING;
      if (loud) loud.to = volume; else player.setVolume(volume);
      player.unMute();
      plain();
      // Told to play while it plays it would draw its sign over the picture.
      if (!play) player.pauseVideo(); else if (player.getPlayerState() !== 1) player.playVideo();
      if (player.getPlayerState() === 1) sample();
      send(play ? PLAYING : PAUSED);
    },
    command(play, ms, volume) {
      if (over || phase === LOADING || phase === READY) return;
      if (volume >= 0) { loud = null; player.setVolume(volume); }
      if (ms >= 0) {
        position = ms;
        const target = map.toVideo(ms, plan.pairs);
        pending = {target, since: clock.now()};
        jump(target);
      }
      if (play === 1) player.playVideo();
      if (play === 0) player.pauseVideo();
      // A paused seek need not cause a state-change event.
      if (ms >= 0 && state === PAUSED && play !== 1) { pending = null; send(PAUSED); }
    },
    // The song is `by` ms further than was thought.
    nudge(by) {
      if (over || phase === LOADING || phase === READY) return;
      plan.pairs = map.nudge(plan.pairs, position, -by);
      position = map.toSong(at(), plan.pairs, plan.total);
      emit({state, ms: Math.round(position), pairs: plan.pairs});
    },
    // The song is heard again.
    hush() { player.mute(); }
  };
}
if (typeof module === 'object') module.exports = bloodifyPlayer;
