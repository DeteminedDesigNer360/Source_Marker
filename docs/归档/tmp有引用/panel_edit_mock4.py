from PIL import Image, ImageDraw, ImageFont

def label_px(s, size):
    px = 0; i = 0; b = s.encode('utf-8')
    while i < len(b):
        c = b[i]
        if c < 0x80: px += (0.25 if c == 32 else 0.62) * size; i += 1
        else:
            ln = 4 if c >= 0xF0 else (2 if 0xC0 <= c < 0xE0 else 3)
            punct = (c == 0xEF and i+1 < len(b) and b[i+1] == 0xBC) or (c == 0xE3 and i+1 < len(b) and b[i+1] == 0x80)
            px += (0.5 if punct else 0.77) * size; i += ln
    return int(px + 0.5)

S = 2
size, pad, bh, gap = 19, 7, 33, 6
FONT = 'C:/Windows/Fonts/msyh.ttc'; FONTB = 'C:/Windows/Fonts/msyhbd.ttc'
def FS(logical_pt, bold=False):  # 把「libass 字号」换成 PIL 像素字号（libass 的 CJK 宽 ≈0.77×字号）
    return int(round(logical_pt * 0.77 * S))
def font(pt, bold=False): return ImageFont.truetype(FONTB if bold else FONT, FS(pt, bold))

COLORS = [(0x71,0x86,0x37),(0xD2,0x2C,0x36),(0xAF,0x8B,0xB1),(0xE9,0x6F,0x24),(0xD0,0xA1,0x2B),(0xFF,0xFF,0xFF),(0x42,0x8D,0xFC),(0x19,0xF4,0xD6)]
NAMES = ['绿','红','紫','橙','黄','白','蓝','青']
MEAS = ImageDraw.Draw(Image.new('RGB',(10,10)))
def textw(t, pt=19, bold=False):
    return MEAS.textlength(t, font=font(pt, bold)) / S
def bw(t): return int(round(textw(t, 19, False))) + 2*pad + 2

class C:
    def __init__(self, d): self.d = d
    def rect(self, x, y, w, h, fill): self.d.rectangle([x*S, y*S, (x+w)*S, (y+h)*S], fill=fill)
    def text(self, x, y, t, fill, pt=19, bold=False, anchor='la'): self.d.text((x*S, y*S), t, font=font(pt, bold), fill=fill, anchor=anchor)

def icon_undo(d, x, y, w, h, fg):
    lw = max(2, int(h*0.13)); cx, cy = x+w*0.52, y+h*0.56; r = w*0.27
    d.arc([(cx-r)*S,(cy-r)*S,(cx+r)*S,(cy+r)*S], 180, 360, fill=fg, width=lw*S)
    # 左端箭头（指向左下）
    ax, ay = cx-r, cy
    d.polygon([((ax-2)*S, (ay-1)*S), ((ax+6)*S, (ay-1)*S), ((ax+2)*S, (ay+7)*S)], fill=fg)

def icon_redo(d, x, y, w, h, fg):
    lw = max(2, int(h*0.13)); cx, cy = x+w*0.48, y+h*0.56; r = w*0.27
    d.arc([(cx-r)*S,(cy-r)*S,(cx+r)*S,(cy+r)*S], 180, 360, fill=fg, width=lw*S)
    ax, ay = cx+r, cy
    d.polygon([((ax+2)*S, (ay-1)*S), ((ax-6)*S, (ay-1)*S), ((ax-2)*S, (ay+7)*S)], fill=fg)

def icon_save(d, x, y, w, h, fg):
    lw = max(2, int(h*0.085)); m = w*0.21
    x0, y0, x1, y1 = x+m, y+m*0.8, x+w-m, y+h-m*0.8
    d.rounded_rectangle([x0*S, y0*S, x1*S, y1*S], radius=int(2.5*S), outline=fg, width=lw*S)
    d.rectangle([(x0+w*0.2)*S, y0*S, (x1-w*0.2)*S, (y0+h*0.2)*S], fill=fg)
    d.rectangle([(x0+w*0.12)*S, (y1-h*0.3)*S, (x1-w*0.12)*S, y1*S], outline=fg, width=lw*S)

def icon_grab(d, x, y, w, h, fg):
    r = max(1.4, w*0.075)
    for cx in (x+w*0.34, x+w*0.66):
        for cy in (y+h*0.31, y+h*0.5, y+h*0.69):
            d.ellipse([(cx-r)*S,(cy-r)*S,(cx+r)*S,(cy+r)*S], fill=fg)


def tbtn(t, bold=False): return int(round(textw(t, 19, bold))) + 2*pad + 2
TWHITE=(255,255,255); GREEN=(124,255,124); RED=(255,90,90)

def draw_edit4(canvas, top, idx='1/3', sel=1, W=0):
    d = ImageDraw.Draw(canvas); C_ = C(d)
    left = 30; y = top + 4; pad = 7; bh = 33; gap = 6
    # ---- 行1 段：正在编辑： idx 时间码 颜色名 ----
    segs = [('正在编辑：', GREEN), (idx + '   00:00:03.000   ', GREEN), ('红', COLORS[sel])]
    x = left + pad; xs = []
    for t,c in segs:
        xs.append((x,t,c)); x += int(round(textw(t, 19, True)))
    w1_text = x
    done_btn = tbtn('完成')
    need1 = (w1_text - left) + gap + done_btn
    # ---- 行2 颜色行 ----
    ctext = '编辑颜色'; tp = int(round(textw(ctext, 19, False)))
    cw = 31
    # 动态 gap 让颜色行总宽 = W
    avail = W - tp - gap - 8*cw
    cgap = avail / 7.0
    cb = [(left + tp + gap + i*(cw+cgap), cw) for i in range(8)]
    w2_end = left + tp + gap + 8*cw + 7*cgap
    y2 = y + bh + gap; y3 = y2 + bh + gap; y4 = y3 + bh + gap
    # ---- 行3 ----
    r3 = []; x = left; fgap = 10
    for t in ['−10帧','−1帧','+1帧','+10帧']:
        w_ = tbtn(t); r3.append((t, x, w_)); x += w_ + fgap
    x_end_frames = x - fgap
    del_w = tbtn('删除'); del_x = left + W - del_w
    r3.append(('删除', del_x, del_w))
    # ---- 行4 ----
    bw4 = tbtn('改正文'); tx = left + bw4 + gap
    base = '正文：'
    avail_txt = (left + W) - tx - int(round(textw(base, 19, False)))
    # 用一串字填到刚好不超过可用宽
    s = '这是第一行正文的内容超长的话就用省略号'
    cur = ''
    for ch in s:
        if int(round(textw(base + cur + ch + '…', 19, False))) > avail_txt: break
        cur += ch
    comment_txt = base + cur + '…'
    w4_end = tx + int(round(textw(comment_txt, 19, False)))
    # ---- 面板底 ----
    C_.rect(left-12, top-10, W+24, (y4+bh+4) - (top-10) + 8, (30,30,34))
    for xx,t,c in xs: C_.text(xx, y+pad-1, t, c, 19, True)
    # 完成：右对齐 W
    bx = left + W - done_btn
    C_.rect(bx, y, done_btn, bh, (48,48,48)); C_.text(bx+done_btn/2, y+bh/2, '完成', TWHITE, 19, False, 'mm')
    # 行2
    C_.text(left, y2+pad-1, ctext, TWHITE, 19, False)
    for i,(sx,sw) in enumerate(cb):
        if i == sel: d.rectangle([(sx-3)*S, (y2-3)*S, (sx+sw+3)*S, (y2+bh+3)*S], outline=(255,255,255), width=2*S)
        cc = tuple(int(v*0.80) for v in COLORS[i])
        C_.rect(sx, y2, sw, bh, cc)
        lum = (0.299*COLORS[i][0]+0.587*COLORS[i][1]+0.114*COLORS[i][2])/255
        C_.text(sx+sw/2, y2+bh/2, NAMES[i], (0,0,0) if lum > 0.55 else (255,255,255), 19, False, 'mm')
    for t,bx,bu in r3:
        C_.rect(bx, y3, bu, bh, (48,48,48)); C_.text(bx+bu/2, y3+bh/2, t, TWHITE, 19, False, 'mm')
    # 行4
    C_.rect(left, y4, bw4, bh, (48,48,48)); C_.text(left+bw4/2, y4+bh/2, '改正文', TWHITE, 19, False, 'mm')
    C_.text(tx, y4+pad-1, comment_txt, TWHITE, 19, False)
    print('idx', idx, '| need1', round(need1-left), '| W', round(W-left), '| gap done-text', round((left+W-done_btn)-w1_text), '| color gap', round(cgap,1), '| frames end', round(x_end_frames-left), 'del_x', round(del_x-left), '| w4_end', round(w4_end-left))
    return (top-10, y4+bh+10, left-12, left-12+W+24)

# 先算 W：三位数(idx 999/999)下 行1 需要的宽
MEAS = ImageDraw.Draw(Image.new('RGB',(10,10)))
def segw(idx):
    x=30+7; x+=int(round(textw('正在编辑：',19,True))); x+=int(round(textw(idx+'   00:00:03.000   ',19,True))); x+=int(round(textw('红',19,True))); return x
need3 = (segw('999/999')-30) + 6 + (int(round(textw('完成',19,False)))+16)
print('need3(999/999)=', need3)
W = max(354, need3)
Wc, Hc = 1000, 2*205 + 20
img = Image.new('RGB', (Wc*S, Hc*S), (26,26,30)); d = ImageDraw.Draw(img)
def caption(y, t): d.text((14*S, y*S), t, font=font(14, True), fill=(120,180,255))
caption(8, '① 备选对齐版（编辑态）：W=%d；完成/删除/正文… 右端都与「青」右端对齐；挪帧 gap 6→10' % W)
draw_edit4(img, 8+28+10, idx='1/3', sel=1, W=W)
caption(213, '② 同一 W，索引最宽三位数 999/999：文字刚好贴到「完成」左侧')
draw_edit4(img, 213+28+10, idx='999/999', sel=1, W=W)
out = r'C:\Users\Frisk\Documents\Source_Marker_United\_tmp\panel_edit_mockup_v4.png'
img.save(out); print('saved', out, img.size)