import sys
from PIL import Image
im=Image.open(sys.argv[1]).convert('RGB'); W,H=im.size; px=im.load()
cols=[]
for x in range(W):
    cnt=0
    for y in range(135,170):
        r,g,b=px[x,y]
        if r>95 and g>95 and b>95 and abs(r-g)<25 and abs(g-b)<25 and abs(r-b)<25: cnt+=1
    if cnt>=2: cols.append(x)
cl=[]
if cols:
    s=p=cols[0]
    for c in cols[1:]:
        if c-p>3: cl.append((s,p)); s=c
        p=c
    cl.append((s,p))
cl=[c for c in cl if c[1]-c[0]>=8]
if len(cl)>=2:
    left=(cl[0][0]+cl[0][1])//2; right=(cl[-1][0]+cl[-1][1])//2
    print('SPAN', right-left, 'L', left, 'R', right)
else:
    print('SPAN -1 clusters', cl[:6])