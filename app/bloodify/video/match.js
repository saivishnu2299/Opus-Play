// Pure functions shared by the native lookup (JavaScriptCore), the visible player and Node tests.
// All public time arguments are milliseconds except the user-facing timing string.
var BloodifyVideo = (() => {
  'use strict';
  const idPattern = /^[A-Za-z0-9_-]{11}$/;
  function videoID(input) {
    const s = String(input || '').trim();
    if (idPattern.test(s)) return s;
    const match = s.match(/^https:\/\/(?:(?:(?:www|m|music)\.)?youtube\.com\/(?:watch\?(?:[^#\s]*&)?v=|embed\/)|youtu\.be\/)([a-zA-Z0-9_-]{11})(?:[?&#][^\s]*)?$/i);
    return match ? match[1] : '';
  }

  // ---- names

  function norm(raw) {
    return String(raw || '').normalize('NFKD').toLowerCase()
      .replace(/\p{M}/gu, '').replace(/&/g, ' and ')
      .replace(/[‘’'"“”]/g, '').replace(/\bm\/v\b/g, 'mv').replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
  }
  const has = (s, t) => !!t && (' ' + s + ' ').includes(' ' + t + ' ');
  // What Spotify adds to a title and a video's title leaves out: "- Remastered 2011", "(feat. X)", '(From "Y")'.
  const extra = /\b(remaster(?:ed)?|version|edit|mix|remix|live|mono|stereo|acoustic|demo|bonus|deluxe|soundtrack|unplugged|session|sped up|slowed|feat|ft|with|from|prod)\b/i;
  function base(title) {
    let s = String(title || '');
    const dash = s.search(/\s[-–]\s/);
    if (dash > 0 && extra.test(s.slice(dash))) s = s.slice(0, dash);
    s = s.replace(/\s*[(\[]([^()\[\]]*)[)\]]/g, (all, inner) => extra.test(inner) ? '' : all)
      .replace(/\s+(?:feat\.?|ft\.)\s+.*$/i, '');
    return norm(s) || norm(title);
  }
  const artists = song => String(song.artist || '').split(', ').map(norm).filter(Boolean);
  function query(song) {
    const title = String(song.title || '').replace(/\s*[(\[](?:feat|ft|with|from)\b[^)\]]*[)\]]/ig, '')
      .replace(/\s[-–]\s.*\b(?:remaster(?:ed)?|version|edit|from)\b.*$/i, '');
    return [String(song.artist || '').split(', ').slice(0, 2).join(' '), title, 'official music video'].join(' ');
  }

  // ---- what the search answers

  const words = v => v ? v.simpleText || (v.runs || []).map(r => r.text || '').join('') : '';
  function clock(text) { // "1:02:03"
    if (!/^\d+(?::\d{2}){1,2}$/.test(text)) return 0;
    return text.split(':').reduce((n, x) => n * 60 + +x, 0) * 1000;
  }
  function count(text) { // "1.2B views", "816 views"
    const m = /^([\d.,]+)\s*([KMB]?)/i.exec(text);
    return m ? parseFloat(m[1].replace(/,/g, '')) * ({K: 1e3, M: 1e6, B: 1e9}[m[2].toUpperCase()] || 1) : 0;
  }
  function results(answer) {
    const rows = [], seen = new Set();
    const walk = (o, deep) => {
      if (!o || typeof o !== 'object' || deep > 24 || rows.length >= 40) return;
      const r = o.videoRenderer;
      if (r) {
        const ms = clock(words(r.lengthText)); // none: live, or not out yet
        if (idPattern.test(r.videoId) && ms && !seen.has(r.videoId)) {
          seen.add(r.videoId);
          const badges = JSON.stringify(r.ownerBadges || '');
          rows.push({id: r.videoId, title: words(r.title), channel: words(r.ownerText), ms,
            views: count(words(r.shortViewCountText) || words(r.viewCountText)),
            artist: badges.includes('VERIFIED_ARTIST'), verified: badges.includes('VERIFIED'),
            generated: /Provided to YouTube by/i.test(JSON.stringify(r.detailedMetadataSnippets || ''))});
        }
        return;
      }
      for (const k in o) walk(o[k], deep + 1);
    };
    walk(answer && answer.contents, 0);
    return rows;
  }

  // ---- which of them it is

  // None of these is the music video, unless the song itself is called so.
  const never = /\b(karaoke|tutorial|instrumental|reaction|reacts|slowed|sped up|nightcore|8d|bass boosted|no bass|cover|covers|audio|teaser|trailer|preview|shorts|behind the scenes|making of|parody|mashup|fan made|fanmade|fan video|unofficial|commentary|interview|dance practice|drum|guitar|piano|bass|1 hour|loop|studio footage|full album|tour|concert|festival|in public|subtitulado|sub espanol|clean)\b/;
  const editions = ['live', 'remix', 'acoustic', 'demo', 'unplugged', 'session', 'sessions', 'extended', 'reprise'];
  const lesser = /\b(?!video version)(animated|choreography|performance|shortened|short version|alternate|alternative|vertical|teil|part|b side|version|ver|dance mix|film|making)\b/;
  const lyric = /\b(lyrics?|letras?|visuali[sz]er|visual|visuals)\b/;
  const official = /\bofficial (?:\w+ ){0,2}?(?:video|mv|clip)\b|\bmusic video\b|\bmv\b|\bvideo oficial\b|\bclip officiel\b|\bvideo song\b|\bvideo version\b/;
  // Labels that publish the videos of their artists, above all of films, on channels of their own.
  const houses = /^(tseries|sonymusic|zeemusic|yrf|tips|saregama|adityamusic|lahari|thinkmusic|speedrecords|eros|hybe|smtown|jyp|ygentertainment|1thek|stonemusic|universalmusic|warnermusic|atlantic|columbia|ultra|spinnin|ministryofsound|monstercat|ncs|subpop|domino|4ad|xlrecordings|warp|ninjatune)/;
  const latin = s => !/[^\p{Script=Latin}\p{N}\p{P}\p{S}\p{Z}]/u.test(s);

  function rank(song, rows) {
    const title = base(song.title), whole = norm(song.title), by = artists(song);
    if (!title || !by.length || !(song.ms > 0)) return [];
    const keys = by.map(a => a.replace(/ /g, ''));
    const fit = [];
    rows.forEach((v, place) => {
      const label = norm(v.title), channel = norm(v.channel).replace(/ /g, '');
      if (!idPattern.test(v.id) || v.generated) return;
      const named = by.some(a => has(label, a));
      // "TheWeekndVEVO", "Queen Official"; a short name has to be the whole of it.
      const bare = channel.replace(/vevo$|^official|official$|music$|tv$/g, '');
      const own = keys.some(k => bare === k || k.length > 3 && channel.includes(k) || v.artist && bare.length > 3 && k.includes(bare));
      if (!named && !own) return;
      // The artist's own video of the same length may bear the title in the other script.
      const abroad = !has(label, title);
      if (abroad && !(own && v.artist && official.test(label) && latin(song.title) !== latin(v.title) && Math.abs(v.ms - song.ms) <= 20000)) return;
      const rest = label.split(title).join(' ');
      const bad = never.exec(rest);
      if (bad && !has(whole, bad[0])) return;
      if (editions.some(t => has(rest.replace('extended video', ''), t) !== has(whole.split(title).join(' '), t))) return;
      const long = v.ms / song.ms;
      if (long > 2.6 || long < 0.4) return;
      fit.push({v, label, rest, own, named, place, late: v.ms - song.ms});
    });
    const most = Math.max(1, ...fit.map(f => f.v.views));
    const list = fit.map(({v, label, rest, own, named, place, late}) => {
      const known = v.artist || v.verified;
      const seen = v.views / most;
      // Anyone can write "official" above a video. It takes the artist's channel, or a verified one that the world watches.
      const trusted = own ? known || seen >= 0.2 : known && v.views >= 1e6 && (seen >= 0.3 || houses.test(norm(v.channel).replace(/ /g, '')));
      const real = official.test(rest), sung = lyric.test(rest);
      const stripped = rest.replace(/\b(official|music|video|mv|hd|4k|8k|remastered|uhd)\b/g, ' ').trim().replace(/ +/g, ' ');
      const exact = !stripped || artists(song).includes(stripped);
      const score = (own ? (known ? 50 : 38) : v.artist ? 25 : v.verified ? 20 : 0) +
        (real ? 25 : /\bofficial\b/.test(rest) ? 8 : 0) + (exact ? 10 : 0) + (named ? 0 : -10) +
        Math.max(-5, 15 + 5 * Math.log10(Math.max(seen, 1e-6))) +
        // A picture with the song's sound is as long as the song; a video without a word for it is mostly longer.
        (own && !real && late > 4000 && late < 150000 ? 8 : Math.abs(late) <= 3000 ? own && !real ? 5 : 10 : Math.abs(late) <= 15000 ? 7 : Math.abs(late) <= 60000 ? 3 : 0) -
        (late < -15000 ? 12 : 0) - (sung ? 30 : 0) - (lesser.test(rest) && !lesser.test(norm(song.title)) ? 15 : 0) - place * 0.5;
      return {id: v.id, title: v.title, channel: v.channel, ms: v.ms, score: Math.round(score * 10) / 10,
        trusted: trusted && !(sung && Math.abs(late) > 20000)};
    });
    return list.sort((a, b) => b.score - a.score || a.id.localeCompare(b.id));
  }
  // The picker shows what is left when nothing can be trusted, so that a hand can choose.
  function pick(song, rows) {
    const list = rank(song, rows), good = list.filter(r => r.trusted && r.score >= 30);
    const other = rows.filter(r => !list.some(x => x.id === r.id));
    // The others that would do too: one may refuse to be shown outside YouTube.
    return {ids: good.slice(0, 3).map(r => r.id), rows: list.concat(other).slice(0, 10)};
  }
  const select = (song, answer) => pick(song, results(answer));

  // The way round when YouTube's search doesn't answer: the videos that Wikidata's editors keep with a song.
  const lookup = song => '"' + base(song.title) + '" ' + String(song.artist || '').split(', ')[0] + ' haswbstatement:P1651';
  function curated(song, answer) {
    const title = base(song.title), ids = [];
    const pages = (answer && answer.query && answer.query.pages || []).slice().sort((a, b) => a.index - b.index);
    for (const p of pages) {
      let e;
      try { e = JSON.parse(p.revisions[0].slots.main.content); } catch (_) { continue; }
      if (!Object.values(e.labels || {}).some(l => base(l.value) === title)) continue;
      for (const c of (e.claims && e.claims.P1651) || []) {
        const id = c.rank !== 'deprecated' && c.mainsnak && c.mainsnak.datavalue && c.mainsnak.datavalue.value;
        if (idPattern.test(id) && !ids.includes(id)) ids.push(id);
      }
    }
    return ids.slice(0, 4);
  }
  // What YouTube's oEmbed says of those. It knows neither length nor views; the editors vouch for them.
  const confirm = (song, told) => pick(song, told.filter(t => t && idPattern.test(t.id)).map(t =>
    ({id: t.id, title: t.title, channel: t.author_name, ms: song.ms, views: 1e9, artist: false, verified: true})));

  // ---- the two clocks
  //
  // Pairs [song, video] in ms: from `song` on, the video runs that much later (or earlier) than the song.

  // "0=15, 90=125" adds a 15s opening and a further 20s at song time 90s.
  // The reverse of an inserted scene holds the song clock at the cut.
  function timing(text, total) {
    const raw = String(text || '').trim();
    if (!raw) return [[0, 0]];
    if (raw.length > 512) return null;
    const pairs = [];
    for (const part of raw.split(',')) {
      const m = /^\s*(\d+(?:\.\d{1,3})?)\s*=\s*(-?\d+(?:\.\d{1,3})?)\s*$/.exec(part);
      if (!m) return null;
      const a = Math.round(+m[1] * 1000), b = Math.round(+m[2] * 1000);
      const prev = pairs[pairs.length - 1];
      if (a >= total || Math.abs(b) > total + 1200000 || (!prev && a !== 0) ||
          (prev && (a <= prev[0] || b - a < prev[1] - prev[0]))) return null;
      pairs.push([a, b]);
    }
    return pairs;
  }
  const written = pairs => pairs.every(p => p[0] === p[1]) ? '' :
    pairs.map(p => p.map(ms => String(Math.round(ms) / 1000)).join('=')).join(', ');

  // What people marked as "not in the song" (SponsorBlock's music_offtopic): an opening, scenes, the credits.
  function scenes(answer, id, total) {
    const own = (Array.isArray(answer) ? answer : []).find(x => x && x.videoID === id);
    const cuts = (own && Array.isArray(own.segments) ? own.segments : [])
      .filter(s => s.category === 'music_offtopic' && s.actionType === 'skip' && s.votes >= 0 && Array.isArray(s.segment))
      .map(s => [s.segment[0] * 1000, s.segment[1] * 1000, (s.videoDuration || 0) * 1000])
      .filter(s => s[1] - s[0] >= 300 && s[0] >= 0 && isFinite(s[1])).sort((a, b) => a[0] - b[0]);
    const pairs = [[0, 0]];
    let shift = 0, to = 0, end = 0;
    for (const [from, till, whole] of cuts) {
      if (till <= to) continue;
      const start = Math.max(from, to);
      to = till;
      if (whole && till >= whole - 1500) { end = Math.round(start); break; } // the credits
      const at = start - shift < 700 ? 0 : Math.round(start - shift);
      if (at >= total) { end = Math.round(start); break; }
      shift += till - start;
      const last = pairs[pairs.length - 1];
      if (at <= last[0]) last[1] = Math.round(last[0] + shift); else pairs.push([at, Math.round(at + shift)]);
    }
    // Credits that begin long before the song is over are a different cut of the song: nothing to end early for.
    if (end && end - shift < total - 25000) end = 0;
    return {pairs, end, marked: cuts.length > 0};
  }

  function toVideo(ms, pairs) {
    let offset = 0;
    for (const [a, b] of pairs) { if (ms < a) break; offset = b - a; }
    return Math.max(0, ms + offset);
  }
  function toSong(ms, pairs, total) {
    let offset = 0;
    for (const [a, b] of pairs) {
      if (ms < b) return Math.max(0, Math.min(total, a, ms - offset));
      offset = b - a;
    }
    return Math.max(0, Math.min(total, ms - offset));
  }
  // Moves the video against the song by hand, from the part that plays on.
  function nudge(pairs, ms, by) {
    let k = 0;
    pairs.forEach((p, i) => { if (ms >= p[0]) k = i; });
    // No scene before this one may get longer than the gap allows: the clock never runs backwards.
    if (k > 0) by = Math.max(by, (pairs[k - 1][1] - pairs[k - 1][0]) - (pairs[k][1] - pairs[k][0]));
    return pairs.map((p, i) => i < k ? p : [p[0], p[1] + by]);
  }
  return {videoID, query, results, rank, select, lookup, curated, confirm, timing, written, scenes, toSong, toVideo, nudge};
})();
if (typeof module === 'object') module.exports = BloodifyVideo;
