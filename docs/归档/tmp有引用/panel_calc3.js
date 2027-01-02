function labelPx(s, size) {
  let px = 0; const b = Buffer.from(s, 'utf8'); let i = 0;
  while (i < b.length) { if (b[i] < 0x80) { px += (b[i]===32?0.25:0.62)*size; i++; } else { let len=3; if (b[i]>=0xF0) len=4; else if (b[i]>=0xC0&&b[i]<0xE0) len=2; const punct=(b[i]===0xEF&&b[i+1]===0xBC)||(b[i]===0xE3&&b[i+1]===0x80); px+=(punct?0.5:0.77)*size; i+=len; } }
  return Math.floor(px+0.5);
}
const size=19, pad=7, gap=6, bh=33;
const btn=(t,w)=> w!==undefined? w : labelPx(t,size)+2*pad+2;
const grab=btn('⠿');
function trow(title, helpW, iconW) {
  const tw = labelPx(title,size)+2*pad;
  const icons = 3*iconW + 2*gap;
  return { x: pad + grab + gap + tw + gap + helpW + gap + icons + gap + btn('×') + gap + btn('−'), tw };
}
const titles=['Source Markers ｜ 1 个标记','Source Markers ｜ 12 个标记','Source Markers','1 个标记','12 个标记','SM ｜ 1 个标记','标记 1','标记：1 个','1 条标记'];
for (const t of titles) console.log(JSON.stringify(t), 'label_px', labelPx(t,size), 'title_w', labelPx(t,size)+2*pad);
console.log('---');
for (const t of ['Source Markers ｜ 1 个标记','1 个标记','Source Markers']) {
  for (const [hw,lw,iw] of [[btn('帮助'),'帮助',33],[btn('帮助'),'帮助',28],[bh,'?icon',33],[28,'?icon',28]]) {
    const r=trow(t,hw,iw); console.log(JSON.stringify(t), lw, iw+'px', '→ row end', r.x);
  }
}