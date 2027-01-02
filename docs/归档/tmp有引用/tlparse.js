function parseBlocks(text) {
  const out = []; let cur = null;
  for (const line of text.split(/\r?\n/)) {
    if (/^tlgrab BEGIN/.test(line)) { cur = { begin: line, frames: [], edge: null, end: null }; out.push(cur); continue; }
    if (!cur) continue;
    if (/^tlgrab END/.test(line)) { cur.end = line; cur = null; continue; }
    if (/^tlgrab EDGE_OUT/.test(line)) { cur.edge = line; continue; }
    if (/^tlgrab k=/.test(line)) { const f = {}; for (const kv of line.replace(/^tlgrab /, '').split(' ')) { const i = kv.indexOf('='); if (i > 0) f[kv.slice(0, i)] = kv.slice(i + 1); } cur.frames.push(f); }
  }
  return out;
}
function summarize(b) {
  const fr = b.frames;
  const first = fr[0], last = fr[fr.length - 1];
  const nn = (f) => f ? f.n.split(',').map(Number) : null;
  const f0 = nn(first), fl = nn(last);
  let maxStep0 = 0, maxStep1 = 0, maxIdx = -1;
  const steps = [];
  for (let i = 1; i < fr.length; i++) {
    const a = nn(fr[i-1]), c = nn(fr[i]);
    const d0 = c[0]-a[0], d1 = c[1]-a[1];
    steps.push([d0, d1]);
    if (Math.abs(d0) > Math.abs(maxStep0)) { maxStep0 = d0; maxIdx = i; }
    if (Math.abs(d1) > Math.abs(maxStep1)) maxStep1 = d1;
  }
  const sym = fr.filter(f => f.sym === 'true').length;
  const tr = fr.filter(f => f.tr === 'true').length;
  const blk = fr.filter(f => f.blk === 'true').length;
  return { frames: fr.length, first: f0, last: fl, edge: !!b.edge, end: b.end ? b.end.replace(/^tlgrab /, '') : null, sym, tr, blk, maxStep0, maxStep1, maxIdx };
}
function lastBlock(text) { const bs = parseBlocks(text); return bs.length ? bs[bs.length - 1] : null; }
module.exports = { parseBlocks, summarize, lastBlock };