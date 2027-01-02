// Opus Play's dress for the video's page, run behind Bloodify's own rules and before its page begins. Whole, the video has one
// strip of words at its upper right and nothing else on it: what plays and stops is in the window's bar below. Lining it up is
// a page of its own: the song above, the video below, and what belongs to what between them.
const op = {on: false, line: [], plan: null, by: 0, drawn: ''};

function ours(on, ground, line) {
  op.on = on; op.line = line; op.drawn = '';
  const root = document.documentElement;
  root.classList.toggle('ours', on);
  root.style.setProperty('--ground', ground);
  opTool();
}

(() => {
  const style = document.createElement('style');
  style.textContent = `
.ours body{color:#f3f4f2;font-weight:500}
.ours #stage,.ours #over{border-radius:0!important}
.ours #over #dark,.ours #over.big #low{display:none}
.ours #over #low{background:var(--ground)}
.ours #row{padding:0 calc(8px*var(--k))}
.ours button{border-radius:0}
.ours #over #still{background:#2548d8;color:#fff}
.ours #say p{font-weight:500;letter-spacing:-.022em;padding:.18em .55em .24em;background:var(--ground);color:#f3f4f2;text-shadow:none}
#strip{display:none}
.ours #over.big #strip{display:flex;top:calc(12px*var(--k));right:calc(24px*var(--k));height:calc(48px*var(--k));align-items:center;gap:calc(22px*var(--k));padding:0 calc(18px*var(--k));background:var(--ground);font-size:calc(15px*var(--k))}
.ours #over.big #strip button{height:calc(36px*var(--k));min-width:0;padding:0;border-bottom:2px solid transparent;border-top:2px solid transparent;color:rgba(243,244,242,.8)}
.ours #over.big #strip button:hover{background:none;color:#fff}
.ours #over.big #strip button.worded{color:#fff;border-bottom-color:#f3f4f2}
.ours #over:not(.sung) #strip .sung{display:none}
.ours.tool #strip,.ours.tool #say,.ours.tool #list,.ours.tool #done2,.ours.tool #still{display:none!important}
#tool{display:none}
.ours.tool #tool{display:block}
#page{position:absolute;inset:0;background:var(--ground)}
#board{position:absolute;left:0;top:0;width:1440px;height:804px;transform-origin:0 0;font-size:15px}
#board>*{position:absolute}
#board h1{left:696px;top:64px;margin:0;font-size:64px;font-weight:500;letter-spacing:-.04em;line-height:1.2;white-space:nowrap}
#sings{left:696px;top:154px;width:680px}
#sings p{margin:0;height:46px;line-height:46px;font-size:30px;letter-spacing:-.022em;overflow:hidden;white-space:nowrap;text-overflow:ellipsis;color:rgba(243,244,242,.62)}
#sings p:hover{color:#fff}
#sings p.now{color:#f3f4f2}
#board button{position:absolute;height:44px;padding:0 15px;color:#f3f4f2}
#board button.box{border:1px solid rgba(243,244,242,.42)}
#board button.main{background:#f3f4f2;color:#1e2022;padding:0 18px}
#board button:hover{background:rgba(243,244,242,.14)}
#board button.main:hover{background:#fff}
#board span{color:rgba(243,244,242,.68);white-space:nowrap}
#board svg{width:1312px;height:300px;left:64px;top:436px;stroke:none;overflow:visible}
@media (prefers-reduced-motion:reduce){.ours #say p{transition:none}}`;
  document.head.append(style);

  const strip = document.createElement('div');
  strip.id = 'strip';
  strip.innerHTML = `<button data-do="words" class="sung" id="wordy">Words on it</button><button data-do="line" class="sung">Line up</button>
<button data-do="match">Another video</button>
<button data-do="mini" title="Mini player"><svg viewBox="0 0 16 16"><path d="M7 12.5H2.2v-9h11.6V7"/><path d="M9 9h4.8v3.5H9z"/></svg></button>
<button data-do="big" title="Back to the panel"><svg viewBox="0 0 16 16"><path d="M3.5 3.5l9 9M12.5 3.5l-9 9"/></svg></button>`;
  document.getElementById('over').append(strip);

  const tool = document.createElement('div');
  tool.id = 'tool';
  tool.innerHTML = `<div id="page"></div><div id="board"><h1>Press the line you hear</h1><div id="sings"></div>
<button class="box" data-op="back" style="left:696px;top:356px">Half a second earlier</button><button class="box" data-op="on" style="left:875px;top:356px">Half a second later</button><span id="shift" style="left:1046px;top:368px"></span>
<span style="left:64px;top:428px">The song</span><svg viewBox="0 0 1312 300"></svg>
<button class="main" data-op="done" style="left:64px;top:752px">Done</button><button data-op="match" style="left:150px;top:752px">Another video</button><button data-op="match" style="left:272px;top:752px">Paste a link</button>
<span style="right:64px;top:765px">Kept for this song, on this Mac</span></div>`;
  document.body.insertBefore(tool, document.getElementById('stage'));
  tool.addEventListener('click', e => {
    const b = e.target.closest('button'), p = e.target.closest('#sings p');
    if (p && lines[+p.dataset.i]) {
      const run = on ? performance.now() - heardAt : 0, by = lines[+p.dataset.i][0] + (on ? 150 : 0) - (at + run);
      if (window.bridge) { window.bridge.nudge(by); op.by += by; }
      opTool();
    } else if (b) {
      const what = b.dataset.op;
      if (what === 'done') { lining(false); return; }
      if (what === 'match') lining(false); else op.by += what === 'on' ? 500 : -500;
      post({do: what});
      opTool();
    }
  });
})();

// Bloodify's own, with ours behind them.
for (const [name, more] of Object.entries({
  look: () => opPlace(),
  words: (all, is) => document.getElementById('wordy').classList.toggle('worded', is),
  lining: is => { if (op.on) { op.by = is ? op.by : 0; document.documentElement.classList.toggle('tool', is && big); opPlace(); opTool(); } },
  tell: (what, args) => { if (what === 'plan') { op.plan = args[0]; op.drawn = ''; opTool(); } },
  heard: data => { if (data.pairs && op.plan) op.plan = {...op.plan, pairs: data.pairs}; opTool(); },
})) {
  const plain = window[name];
  window[name] = (...args) => { const r = plain(...args); more(...args); return r; };
}

// Where the picture stands while it is lined up, in the measures of the board.
function opPlace() {
  if (!op.on || !last || !document.documentElement.classList.contains('tool')) { if (op.moved) { op.moved = false; look(last); } return; }
  if (!big) { op.moved = false; document.documentElement.classList.remove('tool'); return; }
  const z = Math.min(last.w / 1440, last.h / 804), x = (last.w - 1440 * z) / 2;
  document.getElementById('board').style.transform = `translate(${x}px,0) scale(${z})`;
  document.getElementById('stage').style.transform = `translate(${x + 64 * z}px,${76 * z}px) scale(${576 * z / 1280})`;
  op.moved = true;
}

// What belongs to what: each stretch of the song with its stretch of the video, and what the video has besides.
function opTool() {
  if (!document.documentElement.classList.contains('tool')) return;
  const now = Math.max(0, sungAt(at + 250)), W = 1312, pairs = op.plan && op.plan.pairs || [[0, 0]], all = total || 1;
  const sings = document.getElementById('sings');
  const key = now + '/' + lines.length;
  if (sings.dataset.key !== key) {
    sings.dataset.key = key;
    sings.replaceChildren(...[0, 1, 2, 3].map(k => Math.max(0, now - 1) + k).filter(i => i < lines.length).map(i => {
      const p = document.createElement('p');
      p.textContent = lines[i][1] || '♪'; p.dataset.i = i; p.className = i === now ? 'now' : '';
      return p;
    }));
  }
  const by = Math.round(op.by / 100) / 10;
  document.getElementById('shift').textContent = by ? `Now ${Math.abs(by)} s ${by > 0 ? 'later' : 'earlier'}` : 'As it was found';
  const ends = pairs.map((p, i) => i + 1 < pairs.length ? pairs[i + 1][0] : all), lastEnd = pairs[pairs.length - 1][1] + all - pairs[pairs.length - 1][0];
  const film = Math.max(op.plan && op.plan.end || 0, lastEnd), long = Math.max(all, film), X = ms => ms / long * W;
  const n = Math.floor(X(all) / 5), top = Math.max(96, ...op.line), here = X(at), there = X(BloodifyVideo.toVideo(at, pairs));
  const draw = `${JSON.stringify(pairs)}${film}${Math.round(here)}${op.line.length}`;
  if (draw === op.drawn) return;
  op.drawn = draw;
  let s = '';
  for (let i = 0; i < n; i++) {
    const v = op.line.length ? op.line[Math.floor(i / n * op.line.length)] / top : 0, h = Math.max(2, v * v * 52);
    s += `<rect x="${i * 5}" y="${75 - h}" width="2.6" height="${h}" fill="#f3f4f2" opacity="${i * 5 < here ? 1 : .36}"/>`;
  }
  s += `<rect x="0" y="75" width="${X(all)}" height="1" fill="#f3f4f2" opacity=".7"/>`;
  const thread = (a, b, w) => `<path d="M${a} ${w > 1.5 ? 14 : 82}V106L${b} 198V${w > 1.5 ? 284 : 224}" fill="none" stroke="#f3f4f2" stroke-width="${w}"/>`;
  const gap = (from, to, word) => to - from < 500 ? '' : `<rect x="${X(from) + .5}" y="232.5" width="${Math.max(2, X(to - from) - 3)}" height="43" fill="none" stroke="#f3f4f2" stroke-dasharray="4 4" opacity=".62"/><text x="${X(from)}" y="293" fill="#f3f4f2" opacity=".68" font-size="14.5">${word}</text>`;
  const secs = ms => Math.round(ms / 1000) + ' s';
  let end = 0;
  pairs.forEach(([a, b], i) => {
    s += gap(end, b, i ? `A scene, ${secs(b - end)}` : `Opening, ${secs(b)}`);
    const stop = b + ends[i] - a;
    s += `<rect x="${X(b)}" y="232" width="${Math.max(1, X(stop - b) - 2)}" height="44" fill="#f3f4f2" opacity=".66"/>` + thread(X(a), X(b), 1.2) + thread(X(ends[i]), X(stop), 1.2);
    if (!i) s += `<text x="${X(b) + 86}" y="293" fill="#f3f4f2" opacity=".68" font-size="14.5">The video</text>`;
    end = stop;
  });
  s += gap(end, film, 'Titles') + thread(here, there, 2);
  for (const [x, y] of [[here, 75], [there, 254]]) s += `<circle cx="${x}" cy="${y}" r="7.5" fill="#2548d8" stroke="#f3f4f2" stroke-width="2"/>`;
  document.querySelector('#board svg').innerHTML = s;
}
