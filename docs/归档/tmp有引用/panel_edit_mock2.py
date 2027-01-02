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
TGOLD = (255,224,77); TWHITE=(255,255,255); DIMG=(130,130,130); BLUE=(80,208,255)

def draw_edit_A2(canvas, top, idx=1, total=3, sel=1, comment='这是第一行正文的内容，超长的话就用…'):
    d = ImageDraw.Draw(canvas); C_ = C(d)
    left = 30; y = top + 4
    # 行1 状态文字：1/3   00:00:03.000   红   （无任何按钮）
    lead = '%d/%d   00:00:03.000   ' % (idx, total)
    lw = int(round(textw(lead, 19, True))); cw_ = int(round(textw(NAMES[sel], 19, True)))
    w1 = left + pad + lw + cw_
    y2 = y + bh + gap; y3 = y2 + bh + gap; y4 = y3 + bh + gap
    # 行2 颜色行
    ctext = '编辑颜色'; tp = int(round(textw(ctext, 19, False)))
    cw = 31; cx0 = left + tp + gap
    cb = [(cx0 + i*(cw+gap), cw) for i in range(8)]
    w2 = left + tp + gap + 8*cw + 7*gap
    # 行3 按钮
    r3 = []; x = left
    for t in ['−10帧','−1帧','+1帧','+10帧','删除','完成']:
        w_ = tbtn(t); r3.append((t, x, w_)); x += w_ + gap
    w3 = x - gap
    # 行4 改正文 + 正文文字
    bw4 = tbtn('改正文'); tx = left + bw4 + gap
    comment_txt = '正文：' + comment
    w4 = tx + int(round(textw(comment_txt, 19, False)))
    W = max(w1, w2, w3, w4)
    C_.rect(left-12, top-10, (W-left)+24, (y4+bh+4) - (top-10) + 8, (30,30,34))
    # 行1
    C_.text(left+pad, y+pad-1, lead, TGOLD, 19, True)
    C_.text(left+pad+lw, y+pad-1, NAMES[sel], COLORS[sel], 19, True)
    # 行2
    C_.text(left, y2+pad-1, ctext, TWHITE, 19, False)
    for i,(sx,sw) in enumerate(cb):
        if i == sel: d.rectangle([(sx-3)*S, (y2-3)*S, (sx+sw+3)*S, (y2+bh+3)*S], outline=(255,255,255), width=2*S)
        cc = tuple(int(v*0.80) for v in COLORS[i])
        C_.rect(sx, y2, sw, bh, cc)
        lum = (0.299*COLORS[i][0]+0.587*COLORS[i][1]+0.114*COLORS[i][2])/255
        C_.text(sx+sw/2, y2+bh/2, NAMES[i], (0,0,0) if lum > 0.55 else (255,255,255), 19, False, 'mm')
    # 行3
    for t,bx,bwi in r3:
        C_.rect(bx, y3, bwi, bh, (48,48,48)); C_.text(bx+bwi/2, y3+bh/2, t, TWHITE, 19, False, 'mm')
    # 行4
    C_.rect(left, y4, bw4, bh, (48,48,48)); C_.text(left+bw4/2, y4+bh/2, '改正文', TWHITE, 19, False, 'mm')
    C_.text(tx, y4+pad-1, comment_txt, TWHITE, 19, False)
    # 宽度标注
    for i,(yy,ww) in enumerate([(y,w1),(y2,w2),(y3,w3),(y4,w4)], 1):
        C_.text(W+18, yy+pad-2, '%d: %d' % (i, round(ww-left)), (120,120,120), 12, False)
    return (top-10, y4+bh+10, left-12, left-12+W+24)

Wc, Hc = 1000, 260
img = Image.new('RGB', (Wc*S, Hc*S), (26,26,30)); d = ImageDraw.Draw(img)
d.text((14*S, 8*S), '编辑态（方案 A′ · 按 m26476 微调）：行1 纯文字状态；行2 编辑颜色；行3 挪帧4 + 删除 + 完成；行4 改正文 + 正文（截断）', font=font(14, True), fill=(120,180,255))
draw_edit_A2(img, 8+28+10)
out = r'C:\Users\Frisk\Documents\Source_Marker_United\_tmp\panel_edit_mockup_v2.png'
img.save(out); print('saved', out, img.size)