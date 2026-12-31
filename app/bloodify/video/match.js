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

  function norm(raw) {
    return String(raw || '').normalize('NFKD').toLowerCase()
      .replace(/\p{M}/gu, '').replace(/&amp;|&/g, ' and ')
      .replace(/&#39;|&quot;|[’'"]/g, '').replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
  }
  function duration(raw) {
    const m = /^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+(?:\.\d+)?)S)?$/.exec(raw);
    return m ? Math.round(((+m[1] || 0)*3600 + (+m[2] || 0)*60 + (+m[3] || 0))*1000) : 0;
  }
  function playable(v) {
    return idPattern.test(v.id) && v.status?.embeddable === true &&
      v.status.privacyStatus === 'public' && v.status.uploadStatus === 'processed' &&
      v.snippet?.liveBroadcastContent === 'none' &&
      v.contentDetails?.contentRating?.ytRating !== 'ytAgeRestricted' && duration(v.contentDetails?.duration) > 0;
  }

  // Confidence is a ranking heuristic, never proof that a channel is official.
  function rank(song, items) {
    const title = norm(song.title.replace(/\s*[(\[]?(?:feat\.?|ft\.)\s+.*$/i, ''));
    const artist = norm(song.artist.split(', ')[0]);
    const contains = (s, t) => t && (' '+s+' ').includes(' '+t+' ');
    if (!artist || !title || !(song.ms > 0)) return [];
    const artistKey = artist.replace(/ /g,'');
    const seen = new Set(), rows = [];
    for (const v of items) {
      if (!v || !playable(v) || seen.has(v.id)) continue;
      const region = v.contentDetails.regionRestriction;
      if (region && song.region && (region.blocked?.includes(song.region) ||
          (region.allowed && !region.allowed.includes(song.region)))) continue;
      seen.add(v.id);
      const label = norm(v.snippet.title), channel = norm(v.snippet.channelTitle);
      const channelBase = channel.replace(/ /g, '').replace(/(vevo|official|music)$/,'');
      const artistChannel = channelBase === artistKey || channel.replace(/ /g,'') === artistKey;
      if (!contains(label,title) || !(contains(label,artist) || artistChannel)) continue;
      if (/\b(lyrics?|visuali[sz]er|fan made|karaoke|tutorial|instrumental|reaction|slowed|sped up|nightcore|cover|audio only|official audio|trailer|teaser|shorts|behind the scenes)\b/.test(label)) continue;
      const versions = ['live','remix','acoustic','radio edit','clean','extended','remaster','demo','alternate','unplugged'];
      if (versions.some(t => !!contains(label,t) !== !!contains(title,t))) continue;
      const delta = Math.abs(duration(v.contentDetails.duration) - song.ms);
      if (delta > Math.max(90000, song.ms * .45)) continue;
      const official = /\bofficial (?:music |hd |4k )?(?:video|mv)\b|\bmusic video\b/.test(label);
      const stripped = norm(label.replace(/\b(?:official|music video|video|mv|4k|hd|explicit)\b/g,' '));
      const exact = stripped === title || stripped === artist+' '+title || stripped === title+' '+artist;
      const score = (artistChannel ? 40 : 0) + (official ? 25 : 0) + (exact ? 20 : 0) +
        (delta <= 2500 ? 15 : delta <= 8000 ? 8 : 0);
      rows.push({id:v.id, title:v.snippet.title, channel:v.snippet.channelTitle, score, delta,
        eligible: artistChannel && official && exact && delta <= 4000 && (!region || !!song.region)});
    }
    return rows.sort((a,b) => b.score-a.score || a.delta-b.delta || a.id.localeCompare(b.id));
  }
  function select(song, items) {
    const rows = rank(song, items);
    const auto = rows[0]?.eligible && (!rows[1] || rows[0].score - rows[1].score >= 10);
    return {id: auto ? rows[0].id : '', rows};
  }

  // "0=15, 90=125" adds a 15s opening and a further 20s at song time 90s.
  // The reverse of an inserted scene holds the song clock at the cut.
  function timing(text, total) {
    const raw = String(text || '').trim();
    if (!raw) return [[0,0]];
    if (raw.length > 512) return null;
    const pairs = [];
    for (const part of raw.split(',')) {
      const m = /^\s*(\d+(?:\.\d{1,3})?)\s*=\s*(\d+(?:\.\d{1,3})?)\s*$/.exec(part);
      if (!m) return null;
      const a = Math.round(+m[1]*1000), b = Math.round(+m[2]*1000);
      const prev = pairs[pairs.length-1];
      if (a >= total || b > total+600000 || (!prev && a !== 0) ||
          (prev && (a <= prev[0] || b-a < prev[1]-prev[0]))) return null;
      pairs.push([a,b]);
    }
    return pairs;
  }
  function toVideo(ms, pairs) {
    let offset = 0;
    for (const [a,b] of pairs) { if (ms < a) break; offset = b-a; }
    return Math.max(0, ms+offset);
  }
  function toSong(ms, pairs, total) {
    let offset = 0;
    for (const [a,b] of pairs) {
      if (ms < b) return Math.max(0, Math.min(total, a, ms-offset));
      offset = b-a;
    }
    return Math.max(0, Math.min(total, ms-offset));
  }
  return {videoID, duration, select, timing, toSong, toVideo};
})();
if (typeof module === 'object') module.exports = BloodifyVideo;
