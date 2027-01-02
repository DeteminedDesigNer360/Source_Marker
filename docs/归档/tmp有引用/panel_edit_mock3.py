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
TWHITE=(255,255,255); GREEN=(124,255,124); RED=(255,90,90); TGOLD=(255,224,77)

def draw_edit3(canvas, top, variant=1, hover=None):
    d = ImageDraw.Draw(canvas); C_ = C(d)
    left = 30; y = top + 4; sel = 1
    # 行1：正在编辑：1/3   00:00:03.000   红
    parts = [('正在编辑：', GREEN), ('1/3   00:00:03.000   ', GREEN), ('红', COLORS[sel])]
    x = left + pad; xs = []
    for t,c in parts:
        xs.append((x,t,c)); x += int(round(textw(t, 19, True)))
    w1 = x
    y2 = y + bh + gap; y3 = y2 + bh + gap; y4 = y3 + bh + gap
    # 行2
    ctext = '编辑颜色'; tp = int(round(textw(ctext, 19, False)))
    cw = 31; cx0 = left + tp + gap
    cb = [(cx0 + i*(cw+gap), cw) for i in range(8)]
    w2 = left + tp + gap + 8*cw + 7*gap
    # 行3
    r3 = []; x = left
    frames = ['−10帧','−1帧','+1帧','+10帧']
    for t in frames:
        w_ = tbtn(t); r3.append((t, x, w_)); x += w_ + gap
    if variant == 1:
        x += 24 - gap
        for t in ['完成','删除']:
            w_ = tbtn(t); r3.append((t, x, w_)); x += w_ + gap
    else:
        x += 60 - gap
        for t in ['删除']:
            w_ = tbtn(t); r3.append((t, x, w_)); x += w_ + gap
    w3 = x - gap
    if variant == 2:
        w_ = tbtn('完成'); bx = w1 + gap; w1 = bx + w_; r3.append(('__done1', bx, w_))
    # 行4
    bw4 = tbtn('改正文'); tx = left + bw4 + gap
    comment_txt = '正文：这是第一行正文的内容，超长的话就用…'
    w4 = tx + int(round(textw(comment_txt, 19, False)))
    W = max(w1, w2, w3, w4)
    C_.rect(left-12, top-10, (W-left)+24, (y4+bh+4) - (top-10) + 8, (30,30,34))
    for xx,t,c in xs: C_.text(xx, y+pad-1, t, c, 19, True)
    if variant == 2:
        bx = [e for e in r3 if e[0]=='__done1'][0]; r3 = [e for e in r3 if e[0]!='__done1']
        hv = (hover == '完成')
        C_.rect(bx[1], y, bx[2], bh, (40,90,40) if hv else (48,48,48))
        C_.text(bx[1]+bx[2]/2, y+bh/2, '完成', GREEN if hv else TWHITE, 19, False, 'mm')
    C_.text(left, y2+pad-1, ctext, TWHITE, 19, False)
    for i,(sx,sw) in enumerate(cb):
        if i == sel: d.rectangle([(sx-3)*S, (y2-3)*S, (sx+sw+3)*S, (y2+bh+3)*S], outline=(255,255,255), width=2*S)
        cc = tuple(int(v*0.80) for v in COLORS[i])
        C_.rect(sx, y2, sw, bh, cc)
        lum = (0.299*COLORS[i][0]+0.587*COLORS[i][1]+0.114*COLORS[i][2])/255
        C_.text(sx+sw/2, y2+bh/2, NAMES[i], (0,0,0) if lum > 0.55 else (255,255,255), 19, False, 'mm')
    for t,bx,bwi in r3:
        bg = (48,48,48); fg = TWHITE
        if hover == t and t == '删除': bg = (120,40,40); fg = RED
        if hover == t and t == '完成': bg = (40,90,40); fg = GREEN
        C_.rect(bx, y3, bwi, bh, bg); C_.text(bx+bwi/2, y3+bh/2, t, fg, 19, False, 'mm')
    C_.rect(left, y4, bw4, bh, (48,48,48)); C_.text(left+bw4/2, y4+bh/2, '改正文', TWHITE, 19, False, 'mm')
    C_.text(tx, y4+pad-1, comment_txt, TWHITE, 19, False)
    return (top-10, y4+bh+10, left-12, left-12+W+24)

Wc, Hc = 1000, 4*205 + 20
img = Image.new('RGB', (Wc*S, Hc*S), (26,26,30)); d = ImageDraw.Draw(img)
def caption(y, t): d.text((14*S, y*S), t, font=font(14, True), fill=(120,180,255))
caption(8, '① 编辑态 A″：行1 加回「正在编辑：」+ 亮绿 &H7CFF7C（颜色名用该标记颜色）；行3 …调帧4 ×4 …[24px]… 完成 · 删除')
draw_edit3(img, 8+28+10, variant=1)
caption(213, '② hover：删除 → 高亮红色（字红 & 红底）')
draw_edit3(img, 213+28+10, variant=1, hover='删除')
caption(418, '② hover：完成 → 亮绿')
draw_edit3(img, 418+28+10, variant=1, hover='完成')
caption(623, '③ 若行1 太宽时的备选：把「完成」移到行1 右端，行3 = 调帧4 ×4 …[60px]… 删除')
draw_edit3(img, 623+28+10, variant=2)
out = r'C:\Users\Frisk\Documents\Source_Marker_United\_tmp\panel_edit_mockup_v3.png'
img.save(out); print('saved', out, img.size)