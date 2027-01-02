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


def icon_grab(d, x, y, w, h, fg):
    r = max(1.4, w*0.075)
    for cx in (x+w*0.34, x+w*0.66):
        for cy in (y+h*0.31, y+h*0.5, y+h*0.69):
            d.ellipse([(cx-r)*S,(cy-r)*S,(cx+r)*S,(cy+r)*S], fill=fg)

def tblock(t, bold=False): return int(round(textw(t, 19, bold))) + 2*pad
def tbtn(t, bold=False): return int(round(textw(t, 19, bold))) + 2*pad + 2

def draw_edit(canvas, top, variant):
    d = ImageDraw.Draw(canvas); C_ = C(d)
    left = 30; y = top + 4
    sel = 1  # 示例：这条标记是红色（当前默认色=绿）
    rows = []  # (y, x_end)
    # ---- 行 1 ----
    x = left + pad; r1 = []
    gw = tbtn('⠿'); r1.append(('grab', x, gw)); x += gw + gap
    if variant == 'A':
        stat = '正在编辑：00:00:03.000 · 绿 · 正文…'
        sw = tblock(stat); r1.append(('stat', x, sw)); x += sw + gap
        for t in ['×', '−']:
            w_ = tbtn(t); r1.append(('b', x, w_, t)); x += w_ + gap
        w1 = x - gap
    else:
        tw = tblock('3 个标记', True); r1.append(('title', x, tw, '3 个标记')); x += tw + gap
        for t in ['?']:
            w_ = tbtn(t); r1.append(('b', x, w_, t)); x += w_ + gap
        for k in ('icon_undo','icon_redo','icon_save'):
            r1.append(('icon', x, bh, k)); x += bh + gap
        for t in ['×', '−']:
            w_ = tbtn(t); r1.append(('b', x, w_, t)); x += w_ + gap
        w1 = x - gap
    # ---- 行 2 颜色行 ----
    y2 = y + bh + gap; y3 = y2 + bh + gap; y4 = y3 + bh + gap; y5 = y4 + bh + gap
    ctext = '编辑颜色'; tp = int(round(textw(ctext, 19, False)))
    cw = 31; cx0 = left + tp + gap
    cb = [(cx0 + i*(cw+gap), cw) for i in range(8)]
    w2 = left + tp + gap + 8*cw + 7*gap
    # ---- 行 3/4/5 ----
    def rowbtn(yy, labels):
        xx = left; out = []
        for t in labels:
            w_ = tbtn(t); out.append((t, xx, w_)); xx += w_ + gap
        return out, xx - gap
    if variant == 'A':
        r3, w3 = rowbtn(y3, ['−10 帧', '−1 帧', '+1 帧', '+10 帧', '改正文'])
        r4, w4 = rowbtn(y4, ['删除', '完成'])
        stat_y = None
    else:
        stat_y = y3
        r3 = None; w3 = left + tblock('正在编辑：00:00:03.000 · 绿 · 正文…')
        r4, w4 = rowbtn(y4, ['−10 帧', '−1 帧', '+1 帧', '+10 帧', '改正文'])
        r5, w5 = rowbtn(y5, ['删除', '完成'])
    W = max(w1, w2, w3 if variant=='A' else w3, w4 if variant=='A' else max(w4,w5))
    bottom = (y4 + bh) if variant == 'A' else (y5 + bh)
    C_.rect(left-12, top-10, (W-left)+24, (bottom+4) - (top-10) + 8, (30,30,34))
    # 画 行1
    for e in r1:
        k = e[0]
        if k == 'grab':
            C_.rect(e[1], y, e[2], bh, (48,48,48)); icon_grab(d, e[1], y, e[2], bh, (204,204,204))
        elif k == 'stat':
            C_.text(e[1], y+pad-1, '正在编辑：00:00:03.000 · 绿 · 正文…', (255,224,77), 19, True)
        elif k == 'title':
            C_.text(e[1], y+pad-1, e[3], (255,224,77), 19, True)
        elif k == 'b':
            C_.rect(e[1], y, e[2], bh, (48,48,48)); C_.text(e[1]+e[2]/2, y+bh/2, e[3], (255,255,255), 19, False, 'mm')
        elif k == 'icon':
            C_.rect(e[1], y, e[2], bh, (48,48,48)); globals()[e[3]](d, e[1], y, e[2], bh, (255,255,255))
    # 行2
    C_.text(left, y2+pad-1, ctext, (255,255,255), 19, False)
    for i,(sx,sw) in enumerate(cb):
        if i == sel: d.rectangle([(sx-3)*S, (y2-3)*S, (sx+sw+3)*S, (y2+bh+3)*S], outline=(255,255,255), width=2*S)
        c = COLORS[i]; c = tuple(int(v*0.80) for v in c)
        C_.rect(sx, y2, sw, bh, c)
        lum = (0.299*COLORS[i][0]+0.587*COLORS[i][1]+0.114*COLORS[i][2])/255
        C_.text(sx+sw/2, y2+bh/2, NAMES[i], (0,0,0) if lum > 0.55 else (255,255,255), 19, False, 'mm')
    if variant == 'A':
        for t,bx,bwi in r3:
            C_.rect(bx, y3, bwi, bh, (48,48,48)); C_.text(bx+bwi/2, y3+bh/2, t, (255,255,255), 19, False, 'mm')
        for t,bx,bwi in r4:
            C_.rect(bx, y4, bwi, bh, (48,48,48)); C_.text(bx+bwi/2, y4+bh/2, t, (255,255,255), 19, False, 'mm')
        last = y4 + bh
    else:
        C_.text(left, stat_y+pad-1, '正在编辑：00:00:03.000 · 绿 · 正文…', (255,224,77), 19, True)
        for t,bx,bwi in r4:
            C_.rect(bx, y4, bwi, bh, (48,48,48)); C_.text(bx+bwi/2, y4+bh/2, t, (255,255,255), 19, False, 'mm')
        for t,bx,bwi in r5:
            C_.rect(bx, y5, bwi, bh, (48,48,48)); C_.text(bx+bwi/2, y5+bh/2, t, (255,255,255), 19, False, 'mm')
        last = y5 + bh
    return (top-10, last+10, left-12, left-12+W+24)

Wc, Hc = 1000, 2*300 + 20
img = Image.new('RGB', (Wc*S, Hc*S), (26,26,30)); d = ImageDraw.Draw(img)
def caption(y, t): d.text((14*S, y*S), t, font=font(14, True), fill=(120,180,255))
caption(8, 'A · 编辑态 = 4 行（高度不变）：第 1 行标题→状态文字（隐藏 ? 与 3 图标），第 2 行 编辑颜色 + 8 色块，第 3 行 挪帧 4 + 改正文，第 4 行 删除 · 完成')
draw_edit(img, 8+28+10, 'A')
caption(300+8, 'B · 编辑态 = 5 行（+1 行约 39 px）：第 1 行标题照旧，第 2 行 编辑颜色 + 8 色块，第 3 行 状态文字行，第 4 行 挪帧 4 + 改正文，第 5 行 删除 · 完成')
draw_edit(img, 300+8+28+10, 'B')
out = r'C:\Users\Frisk\Documents\Source_Marker_United\_tmp\panel_edit_mockup_v1.png'
img.save(out); print('saved', out, img.size)