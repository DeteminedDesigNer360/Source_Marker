function labelPx(s, size=19){let px=0;const b=Buffer.from(s,'utf8');let i=0;while(i<b.length){const c=b[i];if(c<0x80){px+=(c===32?0.25:0.62)*size;i++;}else{const ln=c>=0xF0?4:(c>=0xE0?3:2);const punct=(c===0xEF&&b[i+1]===0xBC)||(c===0xE3&&b[i+1]===0x80);px+=(punct?0.5:0.77)*size;i+=ln;}}return Math.floor(px+0.5);}
const pad=7,size=19; const bw=t=>labelPx(t,size)+2*pad+2;
console.log('正在编辑：', labelPx('正在编辑：'), '1/3+time', labelPx('1/3   00:00:03.000   '), '红', labelPx('红'));
console.log('R1 =', labelPx('正在编辑：')+labelPx('1/3   00:00:03.000   ')+labelPx('红'));
const r3 = ['−10帧','−1帧','+1帧','+10帧','完成','删除'].reduce((a,t,i)=>a+(i?6:0)+bw(t),0);
console.log('R3 =', r3, '+24 gap =', r3+24);
console.log('R3 no 完成 +24:', ['−10帧','−1帧','+1帧','+10帧','删除'].reduce((a,t,i)=>a+(i?(t==='删除'?24:6):0)+bw(t),0));
console.log('R1 + 完成:', labelPx('正在编辑：')+labelPx('1/3   00:00:03.000   ')+labelPx('红')+6+bw('完成'));