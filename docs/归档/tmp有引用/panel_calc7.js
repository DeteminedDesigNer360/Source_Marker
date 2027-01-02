function labelPx(s, size=19){let px=0;const b=Buffer.from(s,'utf8');let i=0;while(i<b.length){const c=b[i];if(c<0x80){px+=(c===32?0.25:0.62)*size;i++;}else{const ln=c>=0xF0?4:(c>=0xE0?3:2);const punct=(c===0xEF&&b[i+1]===0xBC)||(c===0xE3&&b[i+1]===0x80);px+=(punct?0.5:0.77)*size;i+=ln;}}return Math.floor(px+0.5);}
const pad=7,gap=6,size=19;
const bw=t=>labelPx(t,size)+2*pad+2;
const row=(arr,g=gap)=>arr.reduce((a,t,i)=>a+(i?g:0)+bw(t),0);
for (const t of ['−10帧','−1帧','+1帧','+10帧','−10 帧','−1 帧','+1 帧','+10 帧','删除','完成','改正文','−10','−1','+1','+10']) console.log(JSON.stringify(t), labelPx(t), bw(t));
console.log('R3 compact no-space:', row(['−10帧','−1帧','+1帧','+10帧','删除','完成']), 'gap5:', row(['−10帧','−1帧','+1帧','+10帧','删除','完成'],5), 'gap4:', row(['−10帧','−1帧','+1帧','+10帧','删除','完成'],4));
console.log('R3 with space:', row(['−10 帧','−1 帧','+1 帧','+10 帧','删除','完成']));
console.log('R3 no 帧:', row(['−10','−1','+1','+10','删除','完成']));
for (const t of ['1/3','12/86','00:00:03.000','01:00:06.100','1/3   00:00:03.000   红','1/3  00:00:03.000  红','红','正文：','正文：这是第一行正文的内容','改正文']) console.log(JSON.stringify(t), labelPx(t));
console.log('R1 with 3 gaps 2sp:', labelPx('1/3')+2*5+labelPx('00:00:03.000')+2*5+labelPx('红'));