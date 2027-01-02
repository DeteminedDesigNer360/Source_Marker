function labelPx(s, size) {
  let px = 0; const b = Buffer.from(s, 'utf8'); let i = 0;
  while (i < b.length) { if (b[i] < 0x80) { px += (b[i]===32?0.25:0.62)*size; i++; } else { let len=3; if (b[i]>=0xF0) len=4; else if (b[i]>=0xC0&&b[i]<0xE0) len=2; const punct=(b[i]===0xEF&&b[i+1]===0xBC)||(b[i]===0xE3&&b[i+1]===0x80); px+=(punct?0.5:0.77)*size; i+=len; } }
  return Math.floor(px+0.5);
}
function G(size){const pad=Math.max(6,Math.floor(size*0.4)), bh=size+2*pad, gap=Math.max(4,Math.floor(size*0.35)); const btn=t=>labelPx(t,size)+2*pad+2; return {size,pad,bh,gap,btn};}
function row(g, labels, extra={}) { let x=0; labels.forEach((t,i)=>{ if(i>0) x+=g.gap+(extra[i]||0); x += g.btn(t); }); return x; }
for (const size of [19,28]) {
  const g=G(size);
  const title='Source Markers ｜ 1 个标记'; const tw=labelPx(title,size)+2*g.pad;
  const t1=g.pad+g.btn('⠿')+g.gap+tw;
  const icons3=3*g.bh+2*g.gap; // 3 icons each square bh
  const tEnd=t1+g.gap+g.btn('帮助')+g.gap+icons3+g.gap+g.btn('×')+g.gap+g.btn('−');
  console.log('size',size,'| title row end',tEnd,'(text',tw,'icons',icons3,')');
  console.log('  colors old block 2.9s:', 8*Math.floor(size*2.9)+7*g.gap, ' shrink 2.5s:', 8*Math.floor(size*2.5)+7*g.gap);
  console.log('  R3 short:', row(g,['上一个','打标记','下一个','删除标记']), 'long:', row(g,['上一个标记','打标记','下一个标记','删除标记']));
  console.log('  R4 4btn:', row(g,['标记列表','导入标记','导出标记','标记模式']), ' +改正文:', row(g,['标记列表','改正文','导入标记','导出标记','标记模式']), ' +改正文+按序跳转:', row(g,['标记列表','改正文','按序跳转','导入标记','导出标记','标记模式']));
  console.log('  extras to reach titleEnd:', 'R3long needs', tEnd-row(g,['上一个标记','打标记','下一个标记','删除标记']), '| R4 4btn needs', tEnd-row(g,['标记列表','导入标记','导出标记','标记模式']));
  console.log('  to reach colorsOld(482@19):', 'R3long', (8*Math.floor(size*2.9)+7*g.gap)-row(g,['上一个标记','打标记','下一个标记','删除标记']), 'R4 4btn', (8*Math.floor(size*2.9)+7*g.gap)-row(g,['标记列表','导入标记','导出标记','标记模式']));
}