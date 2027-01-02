function labelPx(s, size=19){let px=0;const b=Buffer.from(s,'utf8');let i=0;while(i<b.length){const c=b[i];if(c<0x80){px+=(c===32?0.25:0.62)*size;i++;}else{const ln=c>=0xF0?4:(c>=0xE0?3:2);const punct=(c===0xEF&&b[i+1]===0xBC)||(c===0xE3&&b[i+1]===0x80);px+=(punct?0.5:0.77)*size;i+=ln;}}return Math.floor(px+0.5);}
const pad=7, gap=6, size=19;
const bw=t=>labelPx(t,size)+2*pad+2;
const items=['−10 帧','−1 帧','+1 帧','+10 帧','改正文','删除','完成','取消','←','→',',','.','[',']','−10','+10','−1','+1','编辑颜色','时间码','正在编辑'];
for(const t of items) console.log(JSON.stringify(t), 'label', labelPx(t), 'btn', bw(t));
console.log('--- 行宽候选');
const row=(arr,extra=0)=>arr.reduce((a,t,i)=>a+(i?gap+(extra||0):0)+bw(t),0);
console.log('R3-edit A [−10帧,−1帧,+1帧,+10帧,改正文]:', row(['−10 帧','−1 帧','+1 帧','+10 帧','改正文']));
console.log('R3-edit B [−10帧,−1帧,+1帧,+10帧]:', row(['−10 帧','−1 帧','+1 帧','+10 帧']));
console.log('R4-edit [改正文,删除,完成]:', row(['改正文','删除','完成']));
console.log('R4-edit [删除,完成]:', row(['删除','完成']));
console.log('R4-edit [改正文,删除,完成,取消]:', row(['改正文','删除','完成','取消']));
for (const t of ['正在编辑：00:00:03.000 · 绿 · 正文','正在编辑：00:00:03.000 · 绿 · 正文…','编辑中 · 00:00:03.000 · 绿 · 正文…','编辑中 · 00:00:03.000 · 绿','00:00:03.000 · 绿 · 正文','正在编辑：00:00:03.000 · 绿']) console.log(JSON.stringify(t), 'label', labelPx(t));