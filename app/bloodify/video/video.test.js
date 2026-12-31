// Offline: no account, network, real track IDs or media required.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const rules = require('./match');
const create = require('./player');
const song = {artist:'Aster Red',title:'Blue Room',ms:180000};
function candidate(title='Aster Red - Blue Room (Official Music Video)',channel='AsterRedVEVO',id='example0001') {
  return {id, snippet:{title,channelTitle:channel,liveBroadcastContent:'none'},
    status:{embeddable:true,privacyStatus:'public',uploadStatus:'processed'},
    contentDetails:{duration:'PT3M'}};
}
test('recognizes only valid IDs and YouTube links', () => {
  for (const prefix of ['','https://youtu.be/','https://www.youtube.com/watch?v=','https://music.youtube.com/watch?list=x&v=']) {
    assert.equal(rules.videoID(prefix+'example0001'),'example0001');
  }
  assert.equal(rules.videoID('https://youtu.be/example0001?x=0'),'example0001');
  for (const bad of ['example00010','https://youtube.com.evil/watch?v=example0001',
      'https://evil.test/youtu.be/example0001','javascript:alert(0)','example0001";']) assert.equal(rules.videoID(bad),'');
});
test('duration parsing and normalization', () => {
  assert.equal(rules.duration('PT1H1M0.5S'),3660500);
  assert.equal(rules.duration('P1D'),0);
  const match = candidate('Áster Red — Blue Room [Official Video]');
  assert.equal(rules.select(song,[match]).id,match.id);
  assert.equal(rules.select(song,[match,match]).rows.length,1);
});
test('a title match alone does not autoplay', () => {
  const cover = candidate(undefined,'Unrelated channel','example0003');
  assert.equal(rules.select(song,[cover]).id,'');
  assert.equal(rules.select(song,[cover,candidate()]).id,'example0001');
  assert.equal(rules.select(song,[candidate('Aster Red - Blue Room Two (Official Video)')]).id,'');
  assert.equal(rules.select(song,[]).id,'');
});
test('ties, regional restrictions and long intros need confirmation', () => {
  const second = candidate(undefined,undefined,'example0002');
  assert.equal(rules.select(song,[candidate(),second]).id,'');
  second.contentDetails.duration = 'PT3M15S';
  assert.equal(rules.select(song,[second]).id,'');
  second.contentDetails = {duration:'PT3M',regionRestriction:{blocked:['XX']}};
  assert.equal(rules.select(song,[second]).id,'');
});
test('filters incompatible versions and non-embeddable or unavailable videos', () => {
  for (const word of ['live','lyrics','cover','slowed','sped up','remix','acoustic','official audio','visualizer']) {
    assert.deepEqual(rules.select(song,[candidate('Aster Red - Blue Room ('+word+')')]).rows,[]);
  }
  for (const change of [{embeddable:false},{privacyStatus:'private'},{uploadStatus:'failed'}]) {
    const c = candidate();
    Object.assign(c.status,change);
    assert.deepEqual(rules.select(song,[c]).rows,[]);
  }
  const c = candidate();
  c.snippet.liveBroadcastContent='upcoming';
  assert.deepEqual(rules.select(song,[c]).rows,[]);
});
test('identity, intros and multiple scene boundaries round-trip', () => {
  const map = rules.timing('0=15, 90=125, 150=190.250',song.ms);
  assert.equal(rules.toVideo(84000,map),99000);
  assert.equal(rules.toVideo(90000,map),125000);
  assert.equal(rules.toSong(5000,map,song.ms),0);
  assert.equal(rules.toSong(114000,map,song.ms),90000);
  assert.equal(rules.toSong(185001,map,song.ms),150000);
  assert.equal(rules.toSong(999999,map,song.ms),song.ms);
  for (const pairs of [map,rules.timing('',song.ms),rules.timing('0=5.4',song.ms)]) {
    for (let ms=0; ms<song.ms; ms+=31) assert.equal(rules.toSong(rules.toVideo(ms,pairs),pairs,song.ms),ms);
  }
});
test('rejects impossible or nonmonotonic sync points', () => {
  for (const bad of ['abc','1=3','0=-1','0=4,2=3','0=5,0=6','0=1,180=182','0=Infinity','0=4,1=6,0=8']) {
    assert.equal(rules.timing(bad,song.ms),null);
  }
});
function rig() {
  const api = {time:0,state:-1,plays:0,pauses:0,
    loadVideoById(data){this.load=data;},cueVideoById(data){this.cue=data;this.state=5;},
    getCurrentTime(){return this.time;},getPlayerState(){return this.state;},
    setVolume(n){this.level=n;},playVideo(){this.plays++;},pauseVideo(){this.pauses++;},
    seekTo(t){this.seek=t;}};
  const YT = {Player:function(_,opts){api.events=opts.events;return api;}};
  const clock = {t:0,origin:'https://test.invalid',now(){return this.t;},
    setInterval(fn){this.tick=fn;return 1;},clearInterval(){this.cleared=true;}};
  const events = [];
  const bridge = create(YT,rules,msg=>events.push(msg),clock);
  const info = {id:'example0001',total:song.ms,ms:84000,pairs:rules.timing('0=15,90=125',song.ms),volume:35,play:true};
  const change = data=>{api.state=data;api.events.onStateChange({data});};
  return {api,clock,events,bridge,info,change};
}
test('player readiness alone cannot start playback', () => {
  const {api,events,bridge,info} = rig();
  api.events.onReady();
  assert.equal(api.load,undefined);
  assert.equal(api.cue,undefined);
  assert.equal(events.at(-1).state,1);
  bridge.start(info);
  assert.deepEqual(api.load,{videoId:info.id,startSeconds:99});
  assert.equal(api.level,35);
});
test('pause, resume, scrubbing and returning to audio use song time', () => {
  const {api,clock,events,bridge,info,change} = rig();
  api.events.onReady(); bridge.start(info);
  api.time=99; change(1);
  api.time=103.125; clock.tick();
  assert.deepEqual(events.at(-1),{state:2,ms:88125});
  bridge.command(0,-1,0);
  assert.equal(api.pauses,1);
  assert.equal(api.level,0);
  change(2); assert.equal(events.at(-1).state,3);
  bridge.command(1,100000,30);
  assert.equal(api.seek,135);
  assert.equal(api.plays,1);
  change(1); assert.equal(events.at(-1).ms,100000);
  api.time=135.125; clock.tick();
  assert.equal(events.at(-1).ms,100125);
  api.time=215; change(0);
  assert.deepEqual(events.at(-1),{state:4,ms:song.ms});
  assert.ok(clock.cleared);
  change(1); assert.equal(events.at(-1).state,4);
});
test('paused entry only cues. A seek while cued stays paused', () => {
  const {api,events,bridge,info} = rig();
  api.events.onReady(); bridge.start({...info,play:false});
  assert.equal(api.load,undefined);
  assert.equal(api.cue.startSeconds,99);
  assert.equal(events.at(-1).state,3);
  bridge.command(-1,100000,-1);
  assert.equal(api.cue.startSeconds,135);
  assert.equal(api.plays,0);
});
test('a stale clock cannot win after consecutive seeks', () => {
  const {api,bridge,info,clock,events,change} = rig();
  api.events.onReady(); bridge.start(info);
  api.time=99; change(1);
  bridge.command(-1,100000,-1); bridge.command(-1,72000,-1);
  api.time=135; clock.tick(); assert.equal(events.at(-1).ms,72000);
  api.time=87.5; clock.tick(); assert.equal(events.at(-1).ms,72500);
});
test('autoplay denial, iframe failure and stale callbacks are explicit', () => {
  const {api,bridge,info,clock,events,change} = rig();
  api.events.onReady(); bridge.start(info);
  api.events.onAutoplayBlocked(); assert.equal(events.at(-1).state,5);
  api.events.onError(); change(1); clock.tick();
  assert.equal(events.at(-1).state,-1);
  assert.ok(clock.cleared);
});
test('a seek that never lands fails without jumping to a bogus time', () => {
  const {api,bridge,info,clock,events,change} = rig();
  api.events.onReady(); bridge.start(info);
  change(1); clock.t=9000; clock.tick();
  assert.deepEqual(events.at(-1),{state:-1,ms:84000});
});
test('the actual embedded script parses and initializes without a CommonJS runtime', () => {
  const read = name=>fs.readFileSync(path.join(__dirname,name),'utf8');
  const html = read('player.html').replace('/* MATCH */',()=>read('match.js')).replace('/* PLAYER */',()=>read('player.js'));
  const src = html.split('<script>')[1].split('</script>')[0];
  const ctx = {window:{setInterval,clearInterval},document:{baseURI:'https://test.invalid/'},
    YT:{Player:function(id,options){assert.equal(id,'player');assert.equal(options.playerVars.origin,'https://test.invalid');}}};
  vm.runInNewContext(src,ctx);
  ctx.onYouTubeIframeAPIReady();
  assert.equal(typeof ctx.window.bridge.start,'function');
  assert.equal(typeof ctx.window.bridge.command,'function');
});
test('region hints reject blocked videos and allow an eligible local match', () => {
  const video = candidate();
  video.contentDetails.regionRestriction = {allowed:['US']};
  assert.equal(rules.select({...song,region:'US'},[video]).id,video.id);
  assert.equal(rules.select({...song,region:'GB'},[video]).rows.length,0);
  video.contentDetails.regionRestriction = {blocked:['US']};
  assert.equal(rules.select({...song,region:'US'},[video]).rows.length,0);
});
test('a paused seek updates the song clock without relying on state change', () => {
  const {bridge,api,info,events} = rig();
  api.events.onReady(); bridge.start({...info,play:false});
  bridge.command(-1,127000,40);
  assert.deepEqual(events.at(-1),{state:3,ms:127000});
  assert.equal(api.cue.startSeconds,162);
});
test('long waits after autoplay denial do not count against the seek timeout', () => {
  const {bridge,api,info,events,clock,change} = rig();
  api.events.onReady(); bridge.start(info);
  api.events.onAutoplayBlocked(); clock.t=45000; change(1);
  api.time=99; clock.tick();
  assert.deepEqual(events.at(-1),{state:2,ms:84000});
});
