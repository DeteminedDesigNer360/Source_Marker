function labelPx(s, size) {
  let px = 0; const b = Buffer.from(s, 'utf8'); let i = 0;
  while (i < b.length) {
    if (b[i] < 0x80) { px += (b[i] === 32 ? 0.25 : 0.62) * size; i++; }
    else {
      let len = 3; if (b[i] >= 0xF0) len = 4; else if (b[i] >= 0xC0 && b[i] < 0xE0) len = 2;
      const punct = (b[i] === 0xEF && b[i+1] === 0xBC) || (b[i] === 0xE3 && b[i+1] === 0x80);
      px += (punct ? 0.5 : 0.77) * size; i += len;
    }
  }
  return Math.floor(px + 0.5);
}
function geo(size) {
  const pad = Math.max(6, Math.floor(size * 0.4));
  const bh = size + 2 * pad;
  const gap = Math.max(4, Math.floor(size * 0.35));
  const btn = (t) => labelPx(t, size) + 2 * pad + 2;
  return { size, pad, bh, gap, btn };
}
function rowSum(G, labels, extraGap = 0) {
  // start x = left; each button placed then x += bw + gap; return end x (excl. trailing gap)
  let x = 0, first = true;
  for (const t of labels) {
    if (!first) x += G.gap + (t.__gap || 0);
    x += G.btn(t.t || t); first = false;
  }
  return x;
}
for (const size of [19, 28]) {
  const G = geo(size);
  console.log('=== size', size, 'pad', G.pad, 'bh', G.bh, 'gap', G.gap);
  const grab = G.btn('⠿');
  const titles = {
    'old (含颜色)': 'Source Markers ｜ 颜色 0 绿 ｜ 1 个标记',
    'new (无颜色)': 'Source Markers ｜ 1 个标记',
    'new2 (无数字)': 'Source Markers ｜ 1 个标记',
  };
  const btnHelp = G.btn('帮助'), btnMin = G.btn('−'), btnX = G.btn('×');
  const iconBtn = G.bh; // 拟：图标按钮 = 正方形 bh
  for (const [k, t] of Object.entries(titles)) {
    const tw = labelPx(t, size) + 2 * G.pad;
    let w1 = G.pad + grab + G.gap + tw; // up through title
    let w2 = w1 + G.gap + btnHelp + G.gap + iconBtn*3 + 2*G.gap + btnX + G.gap + btnMin;
    console.log(' title', k, 'label_px', labelPx(t,size), 'title_w', tw, '| title-only end', w1, '| +帮助+3icon+×+− end', w2);
  }
  const colorRow = 8 * Math.floor(size * 2.9) + 7 * G.gap;
  console.log(' colors row end:', colorRow);
  const r3a = rowSum(G, ['上一个','打标记','下一个','删除标记']);
  const r3b = rowSum(G, ['上一个标记','打标记','下一个标记','删除标记']);
  const r3c = rowSum(G, [{t:'上一个标记'},{t:'打标记',__gap:24},{t:'下一个标记'},{t:'删除标记'}]);
  const r4a = rowSum(G, ['标记列表','导入标记','导出标记','标记模式']);
  const r4b = rowSum(G, ['标记列表','改正文','导入标记','导出标记','标记模式']);
  const r4c = rowSum(G, ['标记列表','按序跳转','导入标记','导出标记','标记模式']);
  console.log(' row3 A 上一个/打标记/下一个/删除标记:', r3a);
  console.log(' row3 B 上一个标记/打标记/下一个标记/删除标记:', r3b);
  console.log(' row3 C B+打标记后大间距24:', r3c);
  console.log(' row4 A 标记列表/导入/导出/标记模式:', r4a);
  console.log(' row4 +改正文:', r4b, ' +按序跳转:', r4c);
  console.log(' buttons px: 打标记', G.btn('打标记'), '删除标记', G.btn('删除标记'), '上一个', G.btn('上一个'), '上一个标记', G.btn('上一个标记'), '标记列表', G.btn('标记列表'), '导入', G.btn('导入标记'), '导出', G.btn('导出标记'), '标记模式', G.btn('标记模式'), '改正文', G.btn('改正文'), '按序跳转', G.btn('按序跳转'), '帮助', btnHelp, '−', btnMin, '×', btnX, '⠿', grab);
}