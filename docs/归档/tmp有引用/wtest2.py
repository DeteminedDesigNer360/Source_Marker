import json
from PIL import Image
items=json.load(open('_tmp/wtest2-meta.json'))
im=Image.open('_tmp/wtest2.png').convert('RGB'); px=im.load()
out={}
for it in items:
    x0=it['x']; y0=it['y']
    xs=[x for y in range(y0-2, y0+24) for x in range(x0-4, min(1590, x0+470)) if px[x,y][1]>150 and px[x,y][0]<150]
    if xs:
        w=max(xs)-min(xs)
        out[it['ch']]=round(w/20.0,2)
    else:
        out[it['ch']]=None
json.dump(out, open('_tmp/wtest2-out.json','w'))
for c in '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ':
    print(repr(c), out.get(c))
print({k:out[k] for k in '/-+=()[].:;,±·…—' if k in out})