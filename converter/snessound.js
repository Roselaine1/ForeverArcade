// SNES sound pack builder: reads Forever Arcade's SavedVariables, renders every learned note the way
// the SNES sound chip (S-DSP) would play it, encodes each as .ogg and lays out a sound pack addon.
// Clean-room: BRR decoding, envelopes and noise follow the documented hardware behaviour; the
// interpolation is a computed Gaussian kernel shaped like the console's (no console ROM data).

// ------------------------------------------------------------------ SavedVariables (Lua) reader
// Parses the table constructors WoW writes: ["k"] = v, [1] = v, plain values, -- comments.
function faParseLua(text) {
  let i = 0;
  const n = text.length;
  function skip() {
    for (;;) {
      while (i < n && text.charCodeAt(i) <= 32) i++;
      if (text.startsWith('--', i)) {
        if (text.startsWith('--[[', i)) { const e = text.indexOf(']]', i); i = e < 0 ? n : e + 2; }
        else { const e = text.indexOf('\n', i); i = e < 0 ? n : e + 1; }
      } else return;
    }
  }
  function str() {
    const q = text[i++];
    let out = '', start = i;
    for (;;) {
      const j = text.indexOf(q, i), b = text.indexOf('\\', i);
      if (j < 0) throw new Error('unterminated string');
      if (b < 0 || b > j) { out += text.slice(start, j); i = j + 1; return out; }
      out += text.slice(start, b);
      const c = text[b + 1];
      i = b + 2;
      if (c === 'n') out += '\n'; else if (c === 't') out += '\t'; else if (c === 'r') out += '\r';
      else if (c >= '0' && c <= '9') {
        let d = c;
        while (d.length < 3 && text[i] >= '0' && text[i] <= '9') d += text[i++];
        out += String.fromCharCode(parseInt(d, 10));
      } else out += c;
      start = i;
    }
  }
  function value() {
    skip();
    const c = text[i];
    if (c === '{') return table();
    if (c === '"' || c === "'") return str();
    const m = /^(-?(?:0x[0-9a-fA-F]+|\d+\.?\d*(?:[eE][-+]?\d+)?|\.\d+)|true|false|nil)/.exec(text.slice(i, i + 64));
    if (!m) throw new Error('unexpected "' + text.slice(i, i + 20) + '"');
    i += m[0].length;
    if (m[0] === 'true') return true;
    if (m[0] === 'false') return false;
    if (m[0] === 'nil') return null;
    return Number(m[0]);
  }
  function table() {
    i++; // {
    const obj = {};
    let idx = 1;
    for (;;) {
      skip();
      if (text[i] === '}') { i++; return obj; }
      let key;
      if (text[i] === '[') {
        i++; key = value(); skip();
        if (text[i] !== ']') throw new Error('expected ]');
        i++; skip();
        if (text[i] !== '=') throw new Error('expected =');
        i++;
        obj[key] = value();
      } else {
        const m = /^[A-Za-z_][A-Za-z0-9_]*\s*=/.exec(text.slice(i, i + 80));
        if (m) { key = m[0].replace(/\s*=$/, ''); i += m[0].length; obj[key] = value(); }
        else obj[idx++] = value();
      }
      skip();
      if (text[i] === ',' || text[i] === ';') i++;
    }
  }
  const result = {};
  for (;;) {
    skip();
    if (i >= n) return result;
    const m = /^[A-Za-z_][A-Za-z0-9_]*\s*=/.exec(text.slice(i, i + 80));
    if (!m) throw new Error('unexpected "' + text.slice(i, i + 20) + '"');
    i += m[0].length;
    result[m[0].replace(/\s*=$/, '')] = value();
  }
}

// ------------------------------------------------------------------ S-DSP voice model
const FA_SNES_RATE = [0, 2048, 1536, 1280, 1024, 768, 640, 512, 384, 320, 256, 192, 160, 128, 96, 80, 64,
  48, 40, 32, 24, 20, 16, 12, 10, 8, 6, 5, 4, 3, 2, 1];

function faHexBytes(h) {
  const out = new Uint8Array(h.length >> 1);
  for (let k = 0; k < out.length; k++) out[k] = parseInt(h.substr(k * 2, 2), 16);
  return out;
}

// sample stream: decodes BRR blocks as the DSP plays them (main data, then the loop forever)
function faBrrStream(smp) {
  const main = faHexBytes(smp.h);
  const data = smp.x ? (() => { const lp = faHexBytes(smp.x); const d = new Uint8Array(main.length + lp.length); d.set(main); d.set(lp, main.length); return d; })() : main;
  const nblocks = data.length / 9 | 0;
  const loopBlock = typeof smp.l === 'number' ? smp.l : -1;
  let block = 0, p1 = 0, p2 = 0, ended = false;
  const buf = new Int32Array(16);
  let pos = 16;
  function decodeBlock() {
    const o = block * 9, hdr = data[o], shift = hdr >> 4, filter = (hdr >> 2) & 3;
    for (let k = 0; k < 16; k++) {
      const byte = data[o + 1 + (k >> 1)];
      let nib = (k & 1) ? (byte & 15) : (byte >> 4);
      if (nib >= 8) nib -= 16;
      let s = (nib << shift) >> 1;
      if (shift >= 13) s = nib < 0 ? -2048 : 0;
      const q2 = p2 >> 1;
      if (filter >= 2) {
        s += p1; s -= q2;
        if (filter === 2) { s += q2 >> 4; s += (p1 * -3) >> 6; }
        else { s += (p1 * -13) >> 7; s += (q2 * 3) >> 4; }
      } else if (filter === 1) { s += p1 >> 1; s += (-p1) >> 5; }
      s = s > 32767 ? 32767 : s < -32768 ? -32768 : s;
      s = ((s * 2 + 32768) & 0xFFFF) - 32768;
      buf[k] = s; p2 = p1; p1 = s;
    }
    const isEnd = hdr & 1, loops = hdr & 2;
    if (isEnd) {
      if (loops && loopBlock >= 0 && loopBlock < nblocks) block = loopBlock;
      else ended = true;
    } else block++;
    if (block >= nblocks) ended = true;
  }
  return {
    next() { // next decoded sample, or null after the sample has ended
      if (pos >= 16) { if (ended) return null; decodeBlock(); pos = 0; }
      return buf[pos++];
    },
    loops: loopBlock >= 0,
  };
}

// Gaussian-shaped 4-tap interpolation (the S-DSP blurs between samples rather than drawing lines)
const FA_GAUSS = (() => {
  const t = [];
  const sig2 = 2 * 0.63 * 0.63;
  for (let f = 0; f < 256; f++) {
    const x = f / 256;
    const d = [1 + x, x, 1 - x, 2 - x].map(v => Math.exp(-v * v / sig2));
    const s = d[0] + d[1] + d[2] + d[3];
    t.push(d.map(v => v / s));
  }
  return t;
})();

// envelope as the DSP runs it: ADSR or GAIN, updated at the rate's period (32 kHz clock).
// end(kind) applies how the note ended: 'r' key-off release, 'x' cut, 'gHH' switch to GAIN HH.
function faEnvelope(a1, a2, g) {
  let env = 0, mode = 'attack', counter = 0, adsr = a1 >= 128, released = false, cut = false;
  if (!adsr && g < 128) env = g * 16;
  function due(rate) {
    const p = FA_SNES_RATE[rate];
    if (!p) return false;
    if (++counter >= p) { counter = 0; return true; }
    return false;
  }
  return {
    step() {
      if (cut) return 0;
      if (released) { env -= 8; if (env < 0) env = 0; return env; }
      if (adsr) {
        if (mode === 'attack') {
          const rate = (a1 & 15) * 2 + 1;
          if (due(rate)) { env += rate === 31 ? 1024 : 32; if (env >= 0x7FF) { env = 0x7FF; mode = 'decay'; } }
        } else if (mode === 'decay') {
          if (due(((a1 >> 4) & 7) * 2 + 16)) {
            env -= ((env - 1) >> 8) + 1;
            if ((env >> 8) <= (a2 >> 5)) mode = 'sustain';
          }
        } else if (due(a2 & 31)) env -= ((env - 1) >> 8) + 1;
      } else if (g >= 128 && due(g & 31)) {
        const m = (g >> 5) & 3;
        if (m === 0) env -= 32;
        else if (m === 1) env -= ((env - 1) >> 8) + 1;
        else if (m === 2) env += 32;
        else env += env < 0x600 ? 32 : 8;
      }
      if (env < 0) env = 0; else if (env > 0x7FF) env = 0x7FF;
      return env;
    },
    end(kind) {
      if (kind === 'r') released = true;
      else if (kind === 'x') cut = true;
      else if (kind && kind[0] === 'g') { adsr = false; g = parseInt(kind.substr(1, 2), 16); if (g < 128) env = g * 16; counter = 0; }
    },
  };
}

// echo as the DSP does it: delay line of EDL x 16 ms, 8-tap FIR, feedback; fed by voice x VOL,
// heard at EVOL. Returns a per-sample processor taking the note's unit-volume output.
function faEcho(e, amp) {
  const s8 = v => (v >= 128 ? v - 256 : v);
  const D = e.d ? e.d * 512 : 4;
  const fb = s8(e.f) / 128, ev = e.v / 128, M = Math.max(1, e.m) / 128;
  const c = [];
  for (let k = 0; k < 8; k++) c.push(s8(parseInt(String(e.c).substr(k * 2, 2), 16) || 0) / 128);
  const ring = new Float64Array(D), hist = new Float64Array(8);
  const inScale = amp / M; // echo input uses the voice volume, not the main volume
  let pos = 0;
  return function (d) {
    const z = ring[pos];
    for (let k = 0; k < 7; k++) hist[k] = hist[k + 1];
    hist[7] = z;
    let y = 0;
    for (let k = 0; k < 8; k++) y += c[k] * hist[k];
    let w = d * inScale + fb * y;
    if (w > 1) w = 1; else if (w < -1) w = -1; // the echo buffer is 16-bit
    ring[pos] = w;
    pos = pos + 1 === D ? 0 : pos + 1;
    return y * ev;
  };
}

// Parses a note key: <sample id | n<clock>>_<a####|g##>_<pitch hex>_<level>[_e<echo>][_c | _t<kind><hold/20ms>]
function faParseNoteKey(key) {
  const p = key.split('_');
  const env = p[1];
  const k = {
    sid: p[0], noise: /^n\d+$/.test(p[0]), nclk: /^n\d+$/.test(p[0]) ? parseInt(p[0].slice(1), 10) : 0,
    a1: env[0] === 'a' ? parseInt(env.substr(1, 2), 16) : 0, a2: env[0] === 'a' ? parseInt(env.substr(3, 2), 16) : 0,
    g: env[0] === 'g' ? parseInt(env.substr(1, 2), 16) : 0,
    pitch: parseInt(p[2], 16), level: parseInt(p[3], 10), echo: null, cont: false, tail: null, endAt: 0,
  };
  for (const t of p.slice(4)) {
    if (t[0] === 'e') k.echo = t.slice(1);
    else if (t === 'c') k.cont = true;
    else if (t[0] === 't') {
      const kind = t[1] === 'g' ? t.substr(1, 3) : t[1];
      k.tail = kind;
      k.endAt = parseInt(t.slice(1 + kind.length), 10) * 0.02;
    }
  }
  return k;
}

const FA_LEVEL_DB = 3; // must match FA.SNES_LEVEL_STEP in UI/SnesAudio.lua
// The console clamps its final mix; WoW adds our files together without that, so leave 3 dB of room.
const FA_HEADROOM = 0.7;

// Renders one learned note to 32 kHz mono floats. st: the game's store (samples, echo);
// holdCs: longest hold seen for this key; baseHoldCs: for continuations, how long the note ran first.
function faRenderNote(key, st, holdCs, baseHoldCs) {
  const k = faParseNoteKey(key);
  const rate = 32000;
  const amp = FA_HEADROOM * Math.pow(10, -k.level * FA_LEVEL_DB / 20);
  const echoP = k.echo ? (st.echo || {})[k.echo] : null;
  if (k.echo && !echoP) return null;
  let src;
  if (k.noise) {
    let lfsr = 0x4000, nc = 0;
    const per = FA_SNES_RATE[k.nclk];
    src = { loops: true, next() {
      if (per && ++nc >= per) { nc = 0; lfsr = (((lfsr << 13) ^ (lfsr << 14)) & 0x4000) ^ (lfsr >> 1); }
      return ((lfsr << 17) >> 16); // 15-bit value doubled, signed
    } };
  } else {
    const smp = (st.samples || {})[k.sid];
    if (!smp) return null;
    src = faBrrStream(smp);
  }
  const env = faEnvelope(k.a1, k.a2, k.g);
  const echo = echoP ? faEcho(echoP, amp) : null;
  // which stretch of the note this file holds
  let from = 0, until;
  if (k.tail !== null) { from = Math.round(k.endAt * rate); until = from + 8 * rate; }
  else if (k.cont) { from = Math.round(Math.min(1.0, Math.max(0.3, (baseHoldCs || 50) / 100)) * rate); until = from + 2 * rate; }
  else if (!src.loops) until = 10 * rate;
  else until = Math.round(Math.min(10, Math.max(0.25, (holdCs || 0) / 100 + 0.08)) * rate);
  const endAt = k.tail !== null ? from : -1;
  const out = new Float32Array(until - from);
  // history of 4 decoded samples; the pitch counter steps P/4096 source samples per output sample
  const hist = [0, 0, 0, 0];
  let frac = 0, ended = false, quietDry = 0, echoQuiet = 0, last = -1, peak = 0;
  const step = k.noise ? 0 : k.pitch;
  function pull() { const s = src.next(); if (s === null) { ended = true; return 0; } return s; }
  for (let q = 0; q < 3; q++) { hist.shift(); hist.push(pull()); }
  for (let t = 0; t < until; t++) {
    if (t === endAt) env.end(k.tail);
    let s;
    if (k.noise) s = src.next();
    else {
      const w = FA_GAUSS[(frac >> 4) & 255];
      s = w[0] * hist[0] + w[1] * hist[1] + w[2] * hist[2] + w[3] * hist[3];
      frac += step;
      while (frac >= 4096) { frac -= 4096; hist.shift(); hist.push(pull()); }
    }
    const e = env.step();
    const d = (s * e / 2048) / 32768;
    let v = d * amp;
    let ey = 0;
    if (echo) { ey = echo(d); v += ey; }
    const av = v < 0 ? -v : v;
    if (av > peak) peak = av;
    if (t >= from) { out[t - from] = v; if (av > 1e-5) last = t - from; }
    // stop once the dry note is over and (with echo) the echo has died away
    const dryDone = ended || (e === 0 && t > 64 && (++quietDry > 1600));
    if (e !== 0) quietDry = 0;
    if (dryDone && t >= from) {
      if (!echo) break;
      echoQuiet = Math.abs(ey) < Math.max(2e-5, peak * 0.003) ? echoQuiet + 1 : 0; // 50 dB down
      if (echoQuiet > 8000) break;
    }
  }
  return out.subarray(0, Math.max(last + 1, 64)); // silent notes still get a (tiny) file
}

// Sound pack folder: named after the game's own addon, or after its title when the game lives in a
// letter pack (several games share that addon).
function faSoundFolder(st, id) {
  if (st.addon && /^ForeverArcade_(Games|SNES)_/.test(st.addon)) return 'ForeverArcade_' + faSlug(st.title || id) + '_Sound';
  return (st.addon || ('ForeverArcade_' + id)) + '_Sound';
}

// Builds every sound pack found in a parsed SavedVariables table (async: yields to the page while
// it works so progress can be shown).
// Returns [{ id, title, folder, files: [{ path, data }], notes, rendered, samples }]
async function faSoundPacks(sv, onProgress) {
  let lastYield = Date.now();
  const db = sv.ForeverArcadeDB || {};
  const all = db.snesNotes || {};
  const packs = [];
  const ids = Object.keys(all);
  let doneNotes = 0, totalNotes = 0;
  for (const id of ids) totalNotes += Object.keys(all[id].notes || {}).length;
  for (const id of ids) {
    const st = all[id];
    const notes = st.notes || {}, samples = st.samples || {};
    const keys = Object.keys(notes).sort();
    if (!keys.length) continue;
    const folder = faSoundFolder(st, id);
    const files = [], manifest = [];
    // longest first stretch per instrument (sample + envelope), for where continuations start
    const instHold = {};
    for (const key of keys) {
      if (/_(c|t[^_]*)$/.test(key)) continue;
      const inst = key.split('_').slice(0, 2).join('_');
      instHold[inst] = Math.max(instHold[inst] || 0, notes[key] || 0);
    }
    // Tails differ only by hold time (20 ms steps); frame timing makes neighbouring steps common, so
    // runs of up to three neighbours share one file (the middle one) and the rest become aliases.
    const alias = {}, tailRuns = {};
    for (const key of keys) {
      const m = /^(.*_t(?:r|x|g[0-9a-f]{2}))(\d+)$/.exec(key);
      if (m) (tailRuns[m[1]] = tailRuns[m[1]] || []).push(+m[2]);
    }
    for (const prefix in tailRuns) {
      const b = tailRuns[prefix].sort((x, y) => x - y);
      for (let i = 0; i < b.length;) {
        let j = i;
        while (j + 1 < b.length && b[j + 1] - b[i] <= 2) j++;
        const rep = b[Math.floor((i + j) / 2)];
        for (let q = i; q <= j; q++) if (b[q] !== rep) alias[prefix + b[q]] = prefix + rep;
        i = j + 1;
      }
    }
    const aliasLines = [];
    for (const key of keys) {
      doneNotes++;
      if (Date.now() - lastYield > 100) {
        if (onProgress) onProgress(doneNotes, totalNotes);
        await new Promise(r => setTimeout(r, 0));
        lastYield = Date.now();
      }
      if (alias[key]) { aliasLines.push('["' + key + '"]="' + alias[key] + '"'); continue; }
      const pcm = faRenderNote(key, st, notes[key], instHold[key.split('_').slice(0, 2).join('_')] || 50);
      if (!pcm || pcm.length < 64) continue;
      const q = /_(c|t[^_]*)$/.test(key) ? 14 : 20; // tails and continuations: a little coarser
      files.push({ path: folder + '/s/' + key + '.ogg', data: FAVorbis.encode(pcm, 32000, q) });
      manifest.push('["' + key + '"]=' + Math.max(1, Math.floor(pcm.length / 320)));
    }
    const title = String(st.title || id).replace(/[\\"\r\n|]/g, '');
    const toc = ['## Interface: 16001, 16002', '## Title: Forever Arcade: ' + title + ' (sound)',
      '## Notes: Sound pack made by the Forever Arcade converter from notes learned while playing.',
      '## LoadOnDemand: 1', '## X-FA-Sound: ' + id, '', 'sound.lua', ''].join('\r\n');
    const lua = ['-- Forever Arcade sound pack (generated). files: note key = length in centiseconds',
      'ForeverArcade_SOUNDS = ForeverArcade_SOUNDS or {}',
      'ForeverArcade_SOUNDS["' + id + '"] = { dir = "Interface\\\\AddOns\\\\' + folder + '\\\\s\\\\", files = {',
      manifest.join(',\n'), '}, alias = {', aliasLines.join(',\n'), '} }', ''].join('\n');
    const enc = new TextEncoder();
    files.unshift({ path: folder + '/' + folder + '.toc', data: enc.encode(toc) },
                  { path: folder + '/sound.lua', data: enc.encode(lua) });
    packs.push({ id, title, folder, files, notes: keys.length, rendered: manifest.length + aliasLines.length,
                 samples: Object.keys(samples).length });
  }
  return packs;
}
