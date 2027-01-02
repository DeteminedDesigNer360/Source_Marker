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

def draw_panel(canvas, c, top, title, read_only, show_grab, show_hint, marker_mode, show_tip, sel=0):
    d = ImageDraw.Draw(canvas); C_ = C(d)
    left = 30
    y1 = top + 4
    # 第1行
    x = left + pad; r1 = []
    if show_grab: r1.append(('grab', x, 31)); x += 31 + gap
    tw = int(round(textw(title, 19, True))) + 2*pad; r1.append(('title', x, tw)); x += tw + gap
    hw = bw('?'); r1.append(('help', x, hw)); x += hw + gap
    for _ in range(3): r1.append(('icon', x, bh)); x += bh + gap
    r1.append(('x', x, bw('×'))); x += bw('×') + gap
    r1.append(('min', x, bw('−'))); x += bw('−'); w1 = x
    # 第2行
    y2 = y1 + bh + gap; y3 = y2 + bh + gap; y4 = y3 + bh + gap
    ctext = '默认颜色'; tp = int(round(textw(ctext, 19, False)))
    cw = 31; cx0 = left + tp + gap
    cb = [(cx0 + i*(cw+gap), cw) for i in range(8)]
    w2 = left + tp + gap + 8*cw + 7*gap
    # 第3行
    x = left; r3 = []
    for t in ['上一个标记','打标记','下一个标记','删除标记']:
        if t == '删除标记': x += 24
        r3.append((t, x, bw(t))); x += bw(t) + gap
    w3 = x - gap
    # 第4行
    x = left; r4 = []
    for t in ['标记列表','导入标记','导出标记','标记模式']:
        r4.append((t, x, bw(t))); x += bw(t) + gap
    if show_hint:
        r4.append(('只读', x, int(round(textw('只读', 19, False))))); x += int(round(textw('只读', 19, False)))
    w4 = x
    W = max(w1, w2, w3, w4)
    print('  rows', title, read_only, 'w=', round(w1-left,1), round(w2-left,1), round(w3-left,1), round(w4-left,1), 'W', round(W-left,1))
    # 面板底（实拍是 &H141414& alpha25）
    C_.rect(left-12, top-10, (W-left)+24, (y4+bh+4) - (top-10) + 8, (30,30,34))
    # 第1行
    for kind, bx, bwi in r1:
        if kind == 'grab':
            C_.rect(bx, y1, bwi, bh, (48,48,48)); icon_grab(d, bx, y1, bwi, bh, (204,204,204))
        elif kind == 'title':
            C_.text(bx+pad, y1+pad-1, title, (255,224,77), 19, True)
        elif kind == 'help':
            C_.rect(bx, y1, bwi, bh, (48,48,48)); C_.text(bx+bwi/2, y1+bh/2, '?', (255,255,255), 19, False, 'mm')
        elif kind in ('x','min'):
            C_.rect(bx, y1, bwi, bh, (48,48,48)); C_.text(bx+bwi/2, y1+bh/2-1, ('×' if kind=='x' else '−'), (255,255,255), 19, False, 'mm')
    icons = [(e[1], e[2]) for e in r1 if e[0]=='icon']
    for i, fn in enumerate((icon_undo, icon_redo, icon_save)): C_.rect(icons[i][0], y1, icons[i][1], bh, (48,48,48)); fn(d, icons[i][0], y1, icons[i][1], bh, (255,255,255))
    # 第2行
    C_.text(left, y2+pad-1, ctext, (255,255,255), 19, False)
    for i,(sx,sw) in enumerate(cb):
        if i == 0: d.rectangle([(sx-3)*S, (y2-3)*S, (sx+sw+3)*S, (y2+bh+3)*S], outline=((150,150,150) if read_only else (255,255,255)), width=2*S)
        c = COLORS[i]
        c = tuple(int(v*(0.42 if read_only else 0.80)) for v in c)
        C_.rect(sx, y2, sw, bh, c)
        lum = (0.299*COLORS[i][0]+0.587*COLORS[i][1]+0.114*COLORS[i][2])/255
        fg = (0,0,0) if lum > 0.55 else (255,255,255)
        if read_only: fg = (150,150,150)
        C_.text(sx+sw/2, y2+bh/2, NAMES[i], fg, 19, False, 'mm')
    # 第3行
    for t, bx, bwi in r3:
        dis = read_only and t in ('打标记','删除标记')
        C_.rect(bx, y3, bwi, bh, (36,36,38) if dis else (48,48,48))
        fg3 = (130,130,130) if dis else ((COLORS[sel] if t == '打标记' else (255,255,255)))
        C_.text(bx+bwi/2, y3+bh/2, t, fg3, 19, False, 'mm')
    # 第4行
    for t, bx, bwi in r4:
        if t == '只读': C_.text(bx, y4+pad-1, t, (170,170,170), 19, False); continue
        act = marker_mode and t == '标记模式'
        C_.rect(bx, y4, bwi, bh, (48,48,48))
        C_.text(bx+bwi/2, y4+bh/2, t, (80,208,255) if act else (255,255,255), 19, act, 'mm')
    # hover 小框示例
    if show_tip:
        tip = '左键 打标记  ·  Alt+左键 打标记+正文'; ts = 14
        tw2 = label_px(tip, ts) + 20; th2 = ts + 12
        bx = r3[1][1]; tx = bx; ty = y3 - th2 - 7
        C_.rect(tx, ty, tw2, th2, (18,18,18)); C_.text(tx+10, ty+5, tip, (255,255,255), ts, False)
    return (top-10, y4+bh+10, left-12, left-12+W+24)

Wc, Hc = 1000, 3*235 + 20
img = Image.new('RGB', (Wc*S, Hc*S), (26,26,30)); d = ImageDraw.Draw(img)
def caption(y, t): d.text((14*S, y*S), t, font=font(14, True), fill=(120,180,255))
caption(8, '① 只读态（启动 3 秒后）：打标记 / 删除标记 / 颜色块置灰；第 4 行右端「只读」')
draw_panel(img, None, 8+28+10, '3 个标记', True, True, True, False, False)
caption(235+8, '② 标记模式（F10 开）：全部可用；「打标记」字色=当前选中色（图示绿）；「标记模式」亮蓝字；无「只读」；示例 hover 小框')
draw_panel(img, None, 235+8+28+10, '3 个标记', False, True, False, True, True)
caption(470+8, '③ 启动前 3 秒（品牌期）：不显示移动抓手，标题只写 Source Markers（首行实测宽 347）')
draw_panel(img, None, 470+8+28+10, 'Source Markers', True, False, True, False, False)
out = r'C:\Users\Frisk\Documents\Source_Marker_United\_tmp\panel_mockup_v5.png'
img.save(out); print('saved', out, img.size)