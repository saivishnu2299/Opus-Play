// Called only from the local top-level document. YouTube owns its entire iframe and soundtrack.
function bloodifyPlayer(YT, map, emit, clock) {
  'use strict';
  let player, request, pendingSeek = null, position = 0, ended = false, state = 0, timer;
  const send = (next) => {
    if (ended) return;
    state = next;
    if (next === 4 || next < 0) { ended = true; clock.clearInterval(timer); }
    emit({state, ms:Math.round(position)});
  };
  function sample() {
    if (ended || !request) return;
    const value = player.getCurrentTime()*1000;
    if (!Number.isFinite(value) || value < 0) return;
    if (pendingSeek !== null) {
      if (pendingSeek.since === null) pendingSeek.since = clock.now();
      // Ignore the old iframe clock between a command and its acknowledgement.
      if (Math.abs(value - pendingSeek.target) > 2200) {
        if (clock.now() - pendingSeek.since < 8000) return;
        send(-1);
        return;
      }
      pendingSeek = null;
    }
    position = map.toSong(value, request.pairs, request.total);
  }
  function change(e) {
    if (!request || ended) return;
    if (e.data === 0) { sample(); send(4); }
    if (e.data === 1 || e.data === 2) {
      sample();
      send(e.data === 1 ? 2 : 3);
    }
  }
  player = new YT.Player('player', {
    width:'100%', height:'100%',
    playerVars:{controls:1, playsinline:1, origin:clock.origin, fs:1},
    events:{
      onReady:() => send(1),
      onStateChange:change,
      onError:() => send(-1),
      onAutoplayBlocked:() => {
        if (pendingSeek) pendingSeek.since = null;
        send(5);
      }
    }
  });
  function start(info) {
    if (ended || request || state !== 1 || !info.id || map.videoID(info.id) !== info.id) return;
    request = info;
    position = info.ms;
    const start = map.toVideo(position, info.pairs);
    const config = {videoId:info.id, startSeconds:start/1000};
    player.setVolume(info.volume);
    if (info.play) {
      pendingSeek = {target:start, since:clock.now()};
      player.loadVideoById(config);
    } else {
      player.cueVideoById(config);
      send(3);
    }
    timer = clock.setInterval(() => {
      if (ended || state !== 2) return;
      sample();
      send(2);
    }, 150);
  }
  function command(play, ms, volume) {
    if (!request || ended) return;
    if (volume >= 0) player.setVolume(volume);
    if (ms >= 0) {
      position = ms;
      const target = map.toVideo(position,request.pairs);
      pendingSeek = {target, since:clock.now()};
      if (player.getPlayerState() === 5) {
        player.cueVideoById({videoId:request.id, startSeconds:target/1000});
        pendingSeek = null;
      } else {
        player.seekTo(target/1000,true);
      }
    }
    if (play === 1) player.playVideo();
    if (play === 0) player.pauseVideo();
    // A paused seek need not cause a state-change event.
    if (ms >= 0 && state === 3 && play !== 1) send(3);
  }
  return {start,command};
}
if (typeof module === 'object') module.exports = bloodifyPlayer;
