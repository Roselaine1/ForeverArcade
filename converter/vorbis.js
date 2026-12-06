// FAVorbis: a small OGG Vorbis encoder for mono audio, written for Forever Arcade's converter page.
// One block size (256 samples, 50% overlap), floor type 1 with 16 posts (Huffman-coded), residue
// type 1 with three partition classes: silent, small values (pairs book) and large values (scalar
// book). Output plays in any Vorbis decoder (WoW uses FMOD). Quality is set by Q, the largest residue
// per band, lowered automatically for noise-like blocks where the ear can't hear the difference.
const FAVorbis = (() => {
  const N = 256, HALF = N / 2;
  const R = 31;                 // residue values -R..R
  const MULT = 2, RANGE = 128;  // floor1 multiplier 2: Y in 0..127, dB index = 2 * Y
  // floor posts (log spaced), listed coarse-to-fine so each is predicted from close neighbours
  const POSTS = [14, 4, 37, 2, 8, 23, 60, 1, 3, 6, 11, 18, 29, 47, 76, 96];
  const XLIST = [0, HALF].concat(POSTS);
  const DB = new Float64Array(256);
  for (let i = 0; i < 256; i++) DB[i] = Math.pow(10, ((i - 255) * 0.546875) / 20);

  // ---------------------------------------------------------------- bits
  function BitWriter() { this.bytes = []; this.cur = 0; this.pos = 0; }
  BitWriter.prototype.write = function (v, n) {
    v = v >>> 0;
    for (let i = 0; i < n; i++) {
      if ((v >>> i) & 1) this.cur |= 1 << this.pos;
      if (++this.pos === 8) { this.bytes.push(this.cur); this.cur = 0; this.pos = 0; }
    }
  };
  BitWriter.prototype.code = function (c, len) { // Huffman codeword, first bit = top of the tree
    for (let b = len - 1; b >= 0; b--) {
      if ((c >>> b) & 1) this.cur |= 1 << this.pos;
      if (++this.pos === 8) { this.bytes.push(this.cur); this.cur = 0; this.pos = 0; }
    }
  };
  BitWriter.prototype.finish = function () {
    if (this.pos > 0) { this.bytes.push(this.cur); this.cur = 0; this.pos = 0; }
    return Uint8Array.from(this.bytes);
  };
  function ilog(v) { let n = 0; while (v > 0) { n++; v = Math.floor(v / 2); } return n; }
  function vfloat(x) { // Vorbis float32: mantissa * 2^(exp - 788)
    if (x === 0) return 0;
    const sign = x < 0 ? 0x80000000 : 0;
    let m = Math.abs(x), e = 788;
    while (m >= 2097152) { m /= 2; e++; }
    while (m < 1048576 && Number.isInteger(m * 2)) { m *= 2; e--; }
    return (sign | (e << 21) | Math.round(m)) >>> 0;
  }

  // ---------------------------------------------------------------- codebooks
  // codewords from lengths exactly as the Vorbis spec assigns them (libvorbis _make_words)
  function makeWords(lengths) {
    const marker = new Array(33).fill(0), out = [];
    for (let i = 0; i < lengths.length; i++) {
      const len = lengths[i];
      let entry = marker[len];
      if (len < 32 && (entry >>> len) !== 0) throw new Error('codebook overpopulated');
      out.push(entry);
      for (let j = len; j > 0; j--) {
        if (marker[j] & 1) { if (j === 1) marker[1]++; else marker[j] = marker[j - 1] * 2; break; }
        marker[j]++;
      }
      for (let j = len + 1; j < 33; j++) {
        if (Math.floor(marker[j] / 2) === entry) { entry = marker[j]; marker[j] = marker[j - 1] * 2; } else break;
      }
    }
    return out;
  }
  function huffLengths(probs) { // optimal code lengths for the given weights
    let nodes = probs.map((p, i) => ({ p, leaves: [i] }));
    const len = new Array(probs.length).fill(0);
    while (nodes.length > 1) {
      nodes.sort((a, b) => a.p - b.p);
      const a = nodes.shift(), b = nodes.shift();
      for (const l of a.leaves.concat(b.leaves)) len[l]++;
      nodes.push({ p: a.p + b.p, leaves: a.leaves.concat(b.leaves) });
    }
    return len;
  }
  // book 0: floor values 0..127 (small corrections are common). book 1: residue partition class
  // (silent / small / large). book 2: large residues, scalar, ordered 0, 1, -1, 2, -2 ...
  // book 3: small residues (-2..2) coded in pairs.
  const RVALS = [0];
  for (let v = 1; v <= R; v++) RVALS.push(v, -v);
  const RPROB = RVALS.map(v => Math.pow(0.84, Math.abs(v)) * (v === 0 ? 2.5 : 1));
  const rlen = huffLengths(RPROB).sort((a, b) => a - b); // probabilities are already descending
  const SP = { '-2': 0.06, '-1': 0.14, '0': 0.6, '1': 0.14, '2': 0.06 };
  const pairProb = [];
  for (let e = 0; e < 25; e++) pairProb.push(SP[(e % 5) - 2] * SP[Math.floor(e / 5) - 2]);
  const BOOKS = [
    { dim: 1, lengths: huffLengths(Array.from({ length: RANGE }, (_, v) => Math.pow(v + 1, -1.4))), lookup: null },
    { dim: 1, lengths: [1, 2, 2], lookup: null },
    { dim: 1, lengths: rlen, lookup: { min: -R, delta: 1, bits: 6, mult: RVALS.map(v => v + R) } },
    { dim: 2, lengths: huffLengths(pairProb), lookup: { min: -2, delta: 1, bits: 3, mult: [0, 1, 2, 3, 4] } },
  ];
  for (const b of BOOKS) b.words = makeWords(b.lengths);
  const RIDX = {}; // value -> entry of book 2
  RVALS.forEach((v, i) => { RIDX[v] = i; });

  // ---------------------------------------------------------------- headers
  function writeBook(w, b) {
    w.write(0x564342, 24); w.write(b.dim, 16); w.write(b.lengths.length, 24);
    w.write(0, 1); w.write(0, 1); // not ordered, not sparse
    for (const l of b.lengths) w.write(l - 1, 5);
    if (!b.lookup) { w.write(0, 4); return; }
    w.write(1, 4);
    w.write(vfloat(b.lookup.min), 32); w.write(vfloat(b.lookup.delta), 32);
    w.write(b.lookup.bits - 1, 4); w.write(0, 1);
    for (const m of b.lookup.mult) w.write(m, b.lookup.bits);
  }
  function headerStart(w, type) { w.write(type, 8); for (const c of 'vorbis') w.write(c.charCodeAt(0), 8); }
  function identHeader(rate) {
    const w = new BitWriter();
    headerStart(w, 1);
    w.write(0, 32); w.write(1, 8); w.write(rate, 32);
    w.write(0, 32); w.write(0, 32); w.write(0, 32);
    w.write(8, 4); w.write(11, 4); // blocksizes 256 and 2048 (only the short one is used)
    w.write(1, 1);
    return w.finish();
  }
  function commentHeader() {
    const w = new BitWriter();
    headerStart(w, 3);
    const vendor = 'Forever Arcade';
    w.write(vendor.length, 32);
    for (const c of vendor) w.write(c.charCodeAt(0), 8);
    w.write(0, 32); w.write(1, 1);
    return w.finish();
  }
  function setupHeader() {
    const w = new BitWriter();
    headerStart(w, 5);
    w.write(BOOKS.length - 1, 8);
    for (const b of BOOKS) writeBook(w, b);
    w.write(0, 6); w.write(0, 16); // one time-domain placeholder
    // floor 1: 4 partitions of class 0 (4 posts, no subclasses, book 0)
    w.write(0, 6); w.write(1, 16);
    w.write(4, 5); for (let i = 0; i < 4; i++) w.write(0, 4);
    w.write(4 - 1, 3); w.write(0, 2); w.write(0 + 1, 8);
    w.write(MULT - 1, 2); w.write(7, 4);
    for (const x of POSTS) w.write(x, 7);
    // residue 1: whole spectrum, partitions of 8, classes {silent, book 3, book 2}, class book 1
    w.write(0, 6); w.write(1, 16);
    w.write(0, 24); w.write(HALF, 24); w.write(8 - 1, 24); w.write(3 - 1, 6); w.write(1, 8);
    w.write(0, 3); w.write(0, 1);   // class 0: no passes
    w.write(1, 3); w.write(0, 1);   // class 1: pass 0
    w.write(1, 3); w.write(0, 1);   // class 2: pass 0
    w.write(3, 8);
    w.write(2, 8);
    // mapping 0: one submap, floor 0, residue 0
    w.write(0, 6); w.write(0, 16); w.write(0, 1); w.write(0, 1); w.write(0, 2);
    w.write(0, 8); w.write(0, 8); w.write(0, 8);
    // mode 0: short block, mapping 0
    w.write(0, 6); w.write(0, 1); w.write(0, 16); w.write(0, 16); w.write(0, 8);
    w.write(1, 1);
    return w.finish();
  }

  // ---------------------------------------------------------------- floor 1 (decoder-exact curve)
  const NPOST = XLIST.length;
  const LOWN = [], HIGHN = [];
  for (let i = 2; i < NPOST; i++) {
    let lo = 0, hi = 1;
    for (let j = 0; j < i; j++) {
      if (XLIST[j] < XLIST[i] && XLIST[j] > XLIST[lo]) lo = j;
      if (XLIST[j] > XLIST[i] && XLIST[j] < XLIST[hi]) hi = j;
    }
    LOWN[i] = lo; HIGHN[i] = hi;
  }
  const SORTED = XLIST.map((x, i) => i).sort((a, b) => XLIST[a] - XLIST[b]);
  function renderPoint(x0, y0, x1, y1, x) {
    const dy = y1 - y0, adx = x1 - x0, ady = Math.abs(dy);
    const off = Math.trunc((ady * (x - x0)) / adx);
    return dy < 0 ? y0 - off : y0 + off;
  }
  function renderLine(x0, y0, x1, y1, v) {
    const dy = y1 - y0, adx = x1 - x0;
    const base = Math.trunc(dy / adx);
    const sy = dy < 0 ? base - 1 : base + 1;
    const ady = Math.abs(dy) - Math.abs(base) * adx;
    let y = y0, err = 0;
    if (x0 < HALF) v[x0] = y;
    for (let x = x0 + 1; x < x1; x++) {
      err += ady;
      if (err >= adx) { err -= adx; y += sy; } else y += base;
      if (x < HALF) v[x] = y;
    }
  }
  // desired Y per post -> coded values and the curve the decoder will draw
  function codeFloor(want) {
    const fin = new Array(NPOST), flag = new Array(NPOST).fill(false), code = new Array(NPOST).fill(0);
    fin[0] = want[0]; fin[1] = want[1]; flag[0] = flag[1] = true;
    for (let i = 2; i < NPOST; i++) {
      const lo = LOWN[i], hi = HIGHN[i];
      const pred = renderPoint(XLIST[lo], fin[lo], XLIST[hi], fin[hi], XLIST[i]);
      const highroom = RANGE - pred, lowroom = pred;
      const room = (highroom < lowroom ? highroom : lowroom) * 2;
      const d = want[i];
      let val;
      if (d === pred) val = 0;
      else if (d > pred) {
        const delta = d - pred;
        val = 2 * delta < room ? 2 * delta : (highroom > lowroom ? d - pred + lowroom : -1);
      } else {
        const delta = pred - d;
        val = 2 * delta - 1 < room ? 2 * delta - 1 : (highroom > lowroom ? -1 : pred - d + highroom - 1);
      }
      if (val < 0 || val >= RANGE) val = 0; // unreachable value: fall back to the prediction
      code[i] = val;
      if (val !== 0) {
        flag[lo] = flag[hi] = flag[i] = true;
        if (val >= room) fin[i] = highroom > lowroom ? val - lowroom + pred : pred - val + highroom - 1;
        else fin[i] = (val & 1) ? pred - ((val + 1) >> 1) : pred + (val >> 1);
      } else fin[i] = pred;
    }
    const curve = new Int32Array(HALF);
    let lx = 0, ly = fin[SORTED[0]] * MULT, hx = 0, hy = ly;
    for (let s = 1; s < NPOST; s++) {
      const i = SORTED[s];
      if (!flag[i]) continue;
      hy = fin[i] * MULT; hx = XLIST[i];
      renderLine(lx, ly, hx, hy, curve);
      lx = hx; ly = hy;
    }
    if (hx < HALF) renderLine(hx, hy, HALF, hy, curve);
    const F = new Float64Array(HALF);
    for (let k = 0; k < HALF; k++) F[k] = DB[curve[k]];
    return { code, F };
  }

  // ---------------------------------------------------------------- transform
  const WIN = new Float64Array(N), COS = [];
  for (let n = 0; n < N; n++) {
    const s = Math.sin(((n + 0.5) / N) * Math.PI);
    WIN[n] = Math.sin((Math.PI / 2) * s * s);
  }
  for (let k = 0; k < HALF; k++) {
    const row = new Float64Array(N);
    for (let n = 0; n < N; n++) row[n] = Math.cos(((2 * Math.PI) / N) * (n + 0.5 + N / 4) * (k + 0.5));
    COS.push(row);
  }
  const SCALE = 4 / N; // matches the decoder's inverse transform (unity gain)
  function mdct(x, off, out) {
    const t = new Float64Array(N);
    for (let n = 0; n < N; n++) t[n] = (x[off + n] || 0) * WIN[n];
    for (let k = 0; k < HALF; k++) {
      const row = COS[k];
      let s = 0;
      for (let n = 0; n < N; n++) s += t[n] * row[n];
      out[k] = s * SCALE;
    }
  }

  // ---------------------------------------------------------------- audio packets
  const SEG = [];
  for (let s = 0; s < NPOST; s++) SEG.push(0);
  function audioPacket(X, Q) {
    const w = new BitWriter();
    w.write(0, 1); // audio packet; one mode, so no mode bits
    let G = 0;
    for (let k = 0; k < HALF; k++) G = Math.max(G, Math.abs(X[k]));
    if (G < 2e-7) { w.write(0, 1); return w.finish(); }
    // noise-like blocks (flat spectrum) are coded more coarsely: the ear hears the noise, not its detail
    let lg = 0, ar = 0;
    for (let k = 4; k < HALF; k++) { const e = X[k] * X[k] + 1e-12; lg += Math.log(e); ar += e; }
    const flat = Math.exp(lg / (HALF - 4)) / (ar / (HALF - 4));
    if (flat > 0.08) Q = Math.max(3, Q * (0.08 / flat));
    // desired step per post: peak of the segments on either side / Q
    const want = new Array(NPOST);
    for (let s = 0; s < NPOST; s++) {
      const i = SORTED[s];
      const a = s > 0 ? XLIST[SORTED[s - 1]] : 0, b = s < NPOST - 1 ? XLIST[SORTED[s + 1]] : HALF;
      let p = 0;
      for (let k = a; k < b && k < HALF; k++) p = Math.max(p, Math.abs(X[k]));
      const step = Math.max(p / Q, G / 1000, 1.2e-7); // nothing finer than 60 dB under the block peak
      let y = Math.floor((20 * Math.log10(step) / 0.546875 + 255) / MULT);
      want[i] = Math.max(0, Math.min(RANGE - 1, y));
    }
    const { code, F } = codeFloor(want);
    w.write(1, 1);
    w.write(want[0], 7); w.write(want[1], 7);
    const B0 = BOOKS[0];
    for (let i = 2; i < NPOST; i++) w.code(B0.words[code[i]], B0.lengths[code[i]]);
    // residue
    const r = new Int32Array(HALF);
    for (let k = 0; k < HALF; k++) {
      let v = Math.round(X[k] / F[k]);
      r[k] = v > R ? R : v < -R ? -R : v;
    }
    const B1 = BOOKS[1], B2 = BOOKS[2], B3 = BOOKS[3];
    for (let p = 0; p < HALF / 8; p++) {
      let m = 0;
      for (let k = p * 8; k < p * 8 + 8; k++) { const a = r[k] < 0 ? -r[k] : r[k]; if (a > m) m = a; }
      const cls = m === 0 ? 0 : m <= 2 ? 1 : 2;
      w.code(B1.words[cls], B1.lengths[cls]);
      if (cls === 1) {
        for (let k = p * 8; k < p * 8 + 8; k += 2) { const e = (r[k] + 2) + (r[k + 1] + 2) * 5; w.code(B3.words[e], B3.lengths[e]); }
      } else if (cls === 2) {
        for (let k = p * 8; k < p * 8 + 8; k++) { const e = RIDX[r[k]]; w.code(B2.words[e], B2.lengths[e]); }
      }
    }
    return w.finish();
  }

  // ---------------------------------------------------------------- Ogg pages
  const CRC = new Uint32Array(256);
  for (let i = 0; i < 256; i++) {
    let c = i << 24;
    for (let j = 0; j < 8; j++) c = (c & 0x80000000) ? ((c << 1) ^ 0x04c11db7) : (c << 1);
    CRC[i] = c >>> 0;
  }
  function page(packets, granule, flags, serial, seq) {
    const segs = [];
    for (const p of packets) {
      let n = p.length;
      while (n >= 255) { segs.push(255); n -= 255; }
      segs.push(n);
    }
    let body = 0;
    for (const p of packets) body += p.length;
    const out = new Uint8Array(27 + segs.length + body);
    out.set([0x4f, 0x67, 0x67, 0x53, 0, flags], 0);
    let g = granule;
    for (let i = 0; i < 8; i++) { out[6 + i] = g % 256; g = Math.floor(g / 256); }
    for (let i = 0; i < 4; i++) { out[14 + i] = (serial >>> (8 * i)) & 255; out[18 + i] = (seq >>> (8 * i)) & 255; }
    out[26] = segs.length;
    out.set(segs, 27);
    let o = 27 + segs.length;
    for (const p of packets) { out.set(p, o); o += p.length; }
    let c = 0;
    for (let i = 0; i < out.length; i++) c = ((c << 8) ^ CRC[((c >>> 24) ^ out[i]) & 255]) >>> 0;
    for (let i = 0; i < 4; i++) out[22 + i] = (c >>> (8 * i)) & 255;
    return out;
  }

  // pcm: Float32Array/Array of samples in -1..1. Returns the .ogg file bytes.
  function encode(pcm, rate, Q) {
    Q = Q || 20;
    const L = pcm.length;
    const P = Math.ceil(L / HALF) + 1;
    const x = new Float64Array((P + 1) * HALF);
    for (let i = 0; i < L; i++) x[HALF + i] = pcm[i];
    const serial = 0x46415652;
    const pages = [page([identHeader(rate)], 0, 2, serial, 0), page([commentHeader(), setupHeader()], 0, 0, serial, 1)];
    let seq = 2, pend = [], pendBytes = 0, segCount = 0;
    const X = new Float64Array(HALF);
    for (let p = 0; p < P; p++) {
      mdct(x, p * HALF, X);
      const pk = audioPacket(X, Q);
      const last = p === P - 1;
      pend.push(pk); pendBytes += pk.length; segCount += Math.floor(pk.length / 255) + 1;
      if (last || pendBytes > 4000 || segCount > 200) {
        const gran = last ? L : p * HALF;
        pages.push(page(pend, gran, last ? 4 : 0, serial, seq++));
        pend = []; pendBytes = 0; segCount = 0;
      }
    }
    let total = 0;
    for (const pg of pages) total += pg.length;
    const out = new Uint8Array(total);
    let o = 0;
    for (const pg of pages) { out.set(pg, o); o += pg.length; }
    return out;
  }
  return { encode, _books: BOOKS };
})();
