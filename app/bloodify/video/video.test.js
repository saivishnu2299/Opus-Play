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

// ---- the search

function found(title='Aster Red - Blue Room (Official Music Video)', channel='AsterRedVEVO', id='example0001', more={}) {
  const {length='3:00', views='40M views', badge='VERIFIED_ARTIST', ...rest} = more;
  return {videoRenderer:{videoId:id, title:{runs:[{text:title}]}, ownerText:{runs:[{text:channel}]},
    lengthText:length ? {simpleText:length} : undefined, shortViewCountText:{simpleText:views},
    ownerBadges:badge ? [{metadataBadgeRenderer:{style:'BADGE_STYLE_TYPE_'+badge}}] : undefined, ...rest}};
}
const answer = (...videos) => ({contents:{twoColumn:{list:[{section:{contents:videos}}]}}});
const best = (s, ...videos) => rules.select(s, answer(...videos)).ids[0] || '';

test('recognizes only valid IDs and YouTube links', () => {
  for (const prefix of ['','https://youtu.be/','https://www.youtube.com/watch?v=','https://music.youtube.com/watch?list=x&v=']) {
    assert.equal(rules.videoID(prefix+'example0001'),'example0001');
  }
  assert.equal(rules.videoID('https://youtu.be/example0001?x=0'),'example0001');
  for (const bad of ['example00010','https://youtube.com.evil/watch?v=example0001',
      'https://evil.test/youtu.be/example0001','javascript:alert(0)','example0001";']) assert.equal(rules.videoID(bad),'');
});
test('reads the search as YouTube nests it, whatever else is in there', () => {
  const rows = rules.results(answer(found(), found(undefined,undefined,'example0002',{length:'1:02:03',views:'1.2B views'}),
    found(undefined,undefined,'example0003',{length:''}), {adSlotRenderer:{}}, found()));
  assert.deepEqual(rows.map(r => [r.id, r.ms, r.views]), [['example0001',180000,4e7],['example0002',3723000,1.2e9]]);
  for (const junk of [undefined, null, {}, {contents:'x'}, []]) assert.deepEqual(rules.results(junk), []);
});
test('what Spotify adds to a title does not hide the video', () => {
  for (const title of ['Blue Room - Remastered 2011','Blue Room - 2004 Remaster','Blue Room (feat. Somebody)','Blue Room (From "A Film")','Blue Room - Radio Edit','Blue Róom']) {
    assert.equal(best({...song,title}, found()), 'example0001', title);
  }
  // A dash that belongs to the name stays.
  assert.equal(best({...song,title:'Blue Room - Red Door'}, found()), '');
});
test('only the artist, or a verified channel the world watches, is believed', () => {
  assert.equal(best(song, found(undefined,'Some Fan','example0003',{badge:null})), '');
  assert.equal(best(song, found(undefined,'Lyric House','example0003',{badge:'VERIFIED',views:'200K views'})), '');
  assert.equal(best(song, found(undefined,'Big Label','example0003',{badge:'VERIFIED',views:'900M views'})), 'example0003');
  assert.equal(best(song, found(undefined,'Some Fan','example0003',{badge:null,views:'90M views'}), found()), 'example0001');
  assert.equal(best(song, found('Aster Red - Blue Moon (Official Music Video)')), '');
});
test('the music video comes before lyrics, audio and other versions', () => {
  const own = (words, id, more) => found('Aster Red - Blue Room '+words, 'Aster Red', id, more);
  assert.equal(best(song, own('(Official Lyric Video)','example0002'), own('(Official Video)','example0003',{length:'4:10'})), 'example0003');
  assert.equal(best(song, own('(Official Lyric Video)','example0002')), 'example0002');
  for (const words of ['(Live)','(Official Audio)','(Karaoke)','(Behind The Scenes)','(Somebody Remix)','(Teaser)','drum cover']) {
    assert.equal(best(song, own(words,'example0002')), '', words);
  }
  assert.equal(best({...song,title:'Blue Room - Live'}, own('(Official Video)','example0002'), own('(Live)','example0003')), 'example0003');
  // YouTube makes a picture with the sound for every song. That is no video.
  assert.equal(best(song, found('Blue Room','Aster Red','example0002',{detailedMetadataSnippets:[{snippetText:{runs:[{text:'Provided to YouTube by A Label'}]}}]})), '');
});
test('a film may be longer than its song, but not anything', () => {
  assert.equal(best(song, found(undefined,undefined,undefined,{length:'7:30'})), 'example0001');
  assert.equal(best(song, found(undefined,undefined,undefined,{length:'34:00'})), '');
  assert.equal(best(song, found(undefined,undefined,undefined,{length:'0:30'})), '');
});
test('a title in another script counts when the artist publishes it at the same length', () => {
  const v = found('Aster Red「青い部屋」Official Music Video','Aster Red','example0004');
  assert.equal(best(song, v), 'example0004');
  assert.equal(best(song, found('Aster Red「青い部屋」Official Music Video','Aster Red','example0004',{length:'5:00'})), '');
});
test('when nothing can be believed there is still a list to choose from', () => {
  const r = rules.select(song, answer(found(undefined,'Some Fan','example0003',{badge:null}), found('Something else','X','example0005')));
  assert.deepEqual([r.ids, r.rows.map(x => x.id)], [[], ['example0003','example0005']]);
});
test('Wikidata stands in: only the entry of this very song, and only with the artist confirmed', () => {
  const entity = (label, id, rank='normal') => ({revisions:[{slots:{main:{content:JSON.stringify({labels:{en:{value:label}},
    claims:{P1651:[{rank,mainsnak:{datavalue:{value:id}}}]}})}}}]});
  const pages = [{index:2,...entity('Blue Room','example0002')},{index:1,...entity('Blue Moon','example0001')},{index:3,...entity('Blue Room','example0003','deprecated')},{index:4,revisions:[]}];
  assert.deepEqual(rules.curated(song,{query:{pages}}), ['example0002']);
  assert.deepEqual(rules.curated(song,undefined), []);
  const told = (author_name, title) => rules.confirm(song,[null,{id:'example0002',title,author_name}]).ids;
  assert.deepEqual(told('Aster Red','Blue Room'), ['example0002']);
  assert.deepEqual(told('Somebody','Blue Room'), []);
});

// ---- the two clocks

test('identity, intros and multiple scene boundaries round-trip', () => {
  const map = rules.timing('0=15, 90=125, 150=190.250',song.ms);
  assert.equal(rules.toVideo(84000,map),99000);
  assert.equal(rules.toVideo(90000,map),125000);
  assert.equal(rules.toSong(5000,map,song.ms),0);
  assert.equal(rules.toSong(114000,map,song.ms),90000);
  assert.equal(rules.toSong(185001,map,song.ms),150000);
  assert.equal(rules.toSong(999999,map,song.ms),song.ms);
  assert.equal(rules.written(map),'0=15, 90=125, 150=190.25');
  assert.equal(rules.written(rules.timing('',song.ms)),'');
  for (const pairs of [map,rules.timing('',song.ms),rules.timing('0=5.4',song.ms)]) {
    for (let ms=0; ms<song.ms; ms+=31) assert.equal(rules.toSong(rules.toVideo(ms,pairs),pairs,song.ms),ms);
  }
});
test('rejects impossible or nonmonotonic sync points', () => {
  for (const bad of ['abc','1=3','0=4,2=3','0=5,0=6','0=1,180=182','0=Infinity','0=4,1=6,0=8']) {
    assert.equal(rules.timing(bad,song.ms),null,bad);
  }
});
const cut = (from, to, more={}) => ({category:'music_offtopic',actionType:'skip',segment:[from,to],videoDuration:246,votes:1,...more});
const marked = (...segments) => [{videoID:'otherhash01',segments:[cut(0,99)]},{videoID:'example0001',segments}];
test('marked openings, scenes and credits become the two clocks', () => {
  const s = rules.scenes(marked(cut(229,246),cut(0,14),cut(104,139)),'example0001',180000);
  assert.deepEqual(s,{pairs:[[0,14000],[90000,139000]],end:229000,marked:true});
  // Overlaps count once; what was voted down, belongs to another video or is no scene doesn't count.
  assert.deepEqual(rules.scenes(marked(cut(0,14),cut(10,20)),'example0001',180000).pairs,[[0,20000]]);
  for (const none of [marked(cut(0,14,{votes:-2})), marked(cut(0,14,{category:'intro'})), [], null, undefined]) {
    assert.deepEqual(rules.scenes(none,'example0001',180000),{pairs:[[0,0]],end:0,marked:false});
  }
  // "Credits" in the middle of the song don't end it.
  assert.equal(rules.scenes(marked(cut(100,246)),'example0001',180000).end,0);
});
test('moved by hand: the opening too, from a scene on only what follows, never backwards', () => {
  const map = rules.timing('0=15, 90=125',song.ms);
  assert.deepEqual(rules.nudge(map,1000,-500),[[0,14500],[90000,124500]]);
  assert.deepEqual(rules.nudge(map,95000,500),[[0,15000],[90000,125500]]);
  assert.deepEqual(rules.nudge(map,95000,-60000),[[0,15000],[90000,105000]]);
  assert.deepEqual(rules.nudge([[0,0]],10000,-500),[[0,-500]]);
  assert.equal(rules.toVideo(200,[[0,-500]]),0);
  assert.equal(rules.toSong(9500,[[0,-500]],song.ms),10000);
});

// ---- the player, against an iframe that takes its time

function rig({start=1700, seek=260, length=230}={}) {
  const w = {t:0, timers:[], events:[], seeks:[], rates:[]};
  const v = {place:0, rate:1, state:-1, since:0, muted:false, level:100, due:0, next:0};
  const roll = () => { if (v.state===1) { v.place += (w.t-v.since)*v.rate; } v.since = w.t; };
  const become = s => { roll(); if (v.state!==s) { v.state=s; api.events.onStateChange({data:s}); } };
  const api = {
    getCurrentTime(){roll();return v.place/1000;}, getDuration(){return length;}, getPlayerState(){return v.state;}, unloadModule(m){w.gone=m;},
    mute(){v.muted=true;}, unMute(){v.muted=false;}, setVolume(n){v.level=n;}, setPlaybackRate(r){roll();v.rate=r;w.rates.push(r);},
    seekTo(s){roll();w.seeks.push(s);v.place=s*1000;v.asked=true;if(v.state===1){become(3);v.due=w.t+seek;v.next=1;}},
    playVideo(){if(v.state!==1&&!v.due){v.due=w.t+(v.state===-1?start:seek);v.next=1;}},
    pauseVideo(){v.due=0;if(v.state!==-1)become(2);}};
  const YT = {Player:function(_,opts){w.options=opts;api.events=opts.events;return api;}};
  const clock = {origin:'https://test.invalid',now:()=>w.t,setInterval(fn){w.timers.push(fn);return 1;},clearInterval(){w.timers=[];w.cleared=true;}};
  const bridge = create(YT,rules,m=>w.events.push({...m,t:w.t}),clock,'example0001');
  const run = (ms,each=()=>{}) => { for (const until=w.t+ms; w.t<until;) { w.t+=10; if(v.due&&w.t>=v.due){v.due=0;become(v.next);} roll(); if(v.state===1&&v.place>=length*1000)become(0); each(); if(w.t%20===0)for(const f of w.timers)f(); } };
  const last = () => w.events.at(-1);
  return {w,v,api,bridge,run,last};
}
const plan = (text='',end=0) => ({pairs:rules.timing(text,song.ms),end,total:song.ms});
// Lets the song play from `from` and the video run after it.
function meet(r,from,text='0=15,90=125',most=9000) {
  const t0=r.w.t;
  r.api.events.onReady();
  r.bridge.plan(plan(text));
  const tell=()=>{ if(r.w.t%100===0) r.bridge.song(from+r.w.t-t0,1); };
  r.bridge.song(from,1);
  for (let k=0;k<most/50&&!r.w.events.some(e=>e.state===1||e.state<0);k++) r.run(50,tell);
  return from+r.w.t-t0;
}
for (const [name,how] of [['quick',{start:300,seek:80}],['usual',{}],['slow',{start:4200,seek:900}]]) {
  test('runs after the song without a sound until they are together: '+name, () => {
    const r=rig(how), at=meet(r,30000);
    assert.equal(r.last().state,1);
    const off=r.v.place-rules.toVideo(at,rules.timing('0=15,90=125',song.ms));
    assert.ok(Math.abs(off)<=(name==='slow'?350:60),'off by '+off);
    assert.equal(r.v.muted,true);
    assert.equal(r.v.rate,1);
    r.bridge.start(true,35);
    assert.deepEqual([r.v.muted,r.v.level,r.last().state],[false,35,2]);
    r.run(1000);
    assert.ok(Math.abs(r.last().ms-(at+1000))<400);
  });
}
test('its sound swells while the song goes, and stays where it was put', () => {
  const r=rig(); meet(r,30000);
  r.bridge.lift(40);
  assert.deepEqual([r.v.muted,r.v.level],[false,0]);
  r.run(100); assert.ok(r.v.level>5&&r.v.level<25);
  r.bridge.start(true,40);
  assert.ok(r.v.level<40);
  r.run(400); assert.equal(r.v.level,40);
  assert.equal(r.w.gone,'captions');
  r.bridge.command(-1,-1,12); r.run(300); assert.equal(r.v.level,12);
});
test('a player that hangs with everything loaded is pushed on', () => {
  const r=rig(); let hung=0;
  const play=r.api.playVideo; r.api.playVideo=()=>{ if(hung++===0){ r.v.state=3; r.v.due=0; } else play.call(r.api); };
  const at=meet(r,30000,'0=15',14000);
  assert.equal(r.last().state,1);
  assert.ok(Math.abs(r.v.place-at-15000)<=100);
  assert.deepEqual(r.w.rates,[]);
});
test('entered paused, it stands still at the very picture', () => {
  const r=rig();
  r.api.events.onReady(); r.bridge.plan(plan('0=15')); r.bridge.song(30000,0);
  r.run(4000);
  assert.equal(r.last().state,1);
  assert.equal(r.v.state,2);
  assert.ok(Math.abs(r.v.place-45000)<600);
  r.bridge.start(false,20);
  assert.equal(r.last().state,3);
  r.run(2000);
  assert.equal(r.v.state,2);
});
test('nothing happens before the scenes and the song are known', () => {
  const r=rig(); r.api.events.onReady(); r.run(3000);
  assert.deepEqual([r.w.seeks,r.w.events],[[],[]]);
});
test('pause, resume and scrubbing use song time', () => {
  const r=rig(); meet(r,30000); r.bridge.start(true,35); r.run(300);
  r.bridge.command(0,-1,0); assert.deepEqual([r.last().state,r.v.level],[3,0]);
  r.bridge.command(-1,100000,-1);
  assert.deepEqual({state:r.last().state,ms:r.last().ms},{state:3,ms:100000});
  assert.equal(r.w.seeks.at(-1),135);
  r.bridge.command(1,-1,30); r.run(1000);
  assert.equal(r.last().state,2);
  assert.ok(r.last().ms>100500&&r.last().ms<101000);
});
test('a stale clock cannot win after consecutive seeks', () => {
  const r=rig(); meet(r,30000); r.bridge.start(true,35);
  r.bridge.command(-1,100000,-1); r.bridge.command(-1,72000,-1);
  r.v.place=135000; r.v.state=1; r.run(100); assert.equal(r.last().ms,72000);
});
test('credits, an early end and the end of the picture', () => {
  let r=rig(); r.api.events.onReady(); r.bridge.plan(plan('0=15',194000)); r.bridge.song(170000,1); r.run(4000,()=>r.bridge.song(170000+r.w.t,1));
  assert.equal(r.last().state,1); r.bridge.start(true,30); r.run(9000,()=>{});
  assert.equal(r.last().state,4); assert.ok(r.w.cleared); assert.ok(r.v.place<194200);
  r=rig({length:120}); meet(r,100000,''); r.bridge.start(true,30); r.run(20000);
  assert.equal(r.last().state,6); assert.ok(Math.abs(r.last().ms-120000)<200);
  r=rig({length:120}); meet(r,140000,''); assert.equal(r.last().state,-5);
});
test('errors tell whether another video would help', () => {
  for (const [data,state] of [[101,-7],[150,-7],[100,-7],[2,-1],[5,-1]]) {
    const r=rig(); r.api.events.onError({data}); assert.equal(r.last().state,state); assert.ok(r.w.cleared);
  }
});
test('moving the song by hand tells the new points and keeps the video running', () => {
  const r=rig(); meet(r,30000,'0=15'); r.bridge.start(true,35); r.run(200);
  const was=r.last().ms, seeks=r.w.seeks.length;
  r.bridge.nudge(500);
  assert.deepEqual(r.last().pairs,[[0,14500]]);
  assert.ok(Math.abs(r.last().ms-was-500)<60);
  assert.equal(r.w.seeks.length,seeks);
});
test('the actual embedded script parses and keeps what it is told too early', () => {
  const read = name=>fs.readFileSync(path.join(__dirname,name),'utf8');
  const html = read('player.html').replace('/* MATCH */',()=>read('match.js')).replace('/* PLAYER */',()=>read('player.js'));
  const src = html.split('<script>')[1].split('</script>')[0];
  const posted = [], made = [];
  const ctx = {window:{setInterval:()=>1,clearInterval(){},webkit:{messageHandlers:{bloodify:{postMessage:m=>posted.push(m)}}}},document:{baseURI:'https://test.invalid/'},
    YT:{Player:function(id,options){made.push([id,options.videoId,options.playerVars.origin]);}}};
  vm.runInNewContext(src,ctx);
  assert.deepEqual(JSON.parse(JSON.stringify(posted)),[{loaded:1}]);
  vm.runInNewContext('tell("song",[1,1]);tell("song",[2,1]);tell("plan",[{pairs:[[0,0]]}])',ctx);
  vm.runInNewContext('globalThis.kept=early.length',ctx); assert.equal(ctx.kept,2);
  ctx.onYouTubeIframeAPIReady(); assert.equal(made.length,0);
  vm.runInNewContext('show("example0001")',ctx);
  assert.deepEqual(made,[['player','example0001','https://test.invalid']]);
  assert.equal(typeof ctx.window.bridge.start,'function');
});
