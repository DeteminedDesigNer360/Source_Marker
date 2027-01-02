function labelPx(s, size=19) {
  let px = 0; const b = Buffer.from(s, 'utf8'); let i = 0;
  while (i < b.length) { if (b[i] < 0x80) { px += (b[i]===32?0.25:0.62)*size; i++; } else { let len=3; if (b[i]>=0xF0) len=4; else if (b[i]>=0xC0&&b[i]<0xE0) len=2; const punct=(b[i]===0xEF&&b[i+1]===0xBC)||(b[i]===0xE3&&b[i+1]===0x80); px+=(punct?0.5:0.77)*size; i+=len; } }
  return Math.floor(px+0.5);
}
const size=19, pad=7, gap=6, bh=33;
const bw=(t)=>labelPx(t,size)+2*pad+2;
const grab=bw('⠿'), helpTxt=bw('帮助'), helpQ=bw('?'), x=bw('×'), minus=bw('−');
console.log('grab',grab,'帮助',helpTxt,'?',helpQ,'×',x,'−',minus);
function titleRow(title, withGrab, helpW, iconW) {
  const tw=labelPx(title,size)+2*pad;
  let w=pad + (withGrab? grab+gap:0) + tw + gap + helpW + gap + (3*iconW+2*gap) + gap + x + gap + minus;
  return Math.round(w);
}
console.log('--- 首行');
for (const [t,label] of [['Source Markers','品牌(启动)'],['1 个标记','1 个标记'],['12 个标记','12 个标记']]) {
  console.log(label, '| 现状(grab,帮助,33):', titleRow(t,true,helpTxt,33), '| 无grab+帮助:', titleRow(t,false,helpTxt,33), '| 无grab+?:', titleRow(t,false,helpQ,33), '| 无grab+?+28icon:', titleRow(t,false,helpQ,28), '| grab+?:', titleRow(t,true,helpQ,33));
}
console.log('--- 颜色行前缀');
for (const p of ['默认','默认颜色','默认色','当前色']) console.log(p, 'w', labelPx(p,size), '→ 颜色行', 290 + gap + labelPx(p,size));
console.log('--- 只读提示文本');
const cands=['只读','只读 · F10','只读：按 F10 进入标记模式','只读 · 按 F10 进入标记模式','按 F10 进入标记模式','只读（F10 进标记模式）','只读｜F10 进标记模式','只读：F10 解锁','只读 · F10 解锁','只读（按 F10）','只读 · 按 F10 解锁'];
for (const c of cands) console.log(JSON.stringify(c), 'w', labelPx(c,size));
console.log('第4行 318 + 6 + 只读 =', 318+6+labelPx('只读',size));