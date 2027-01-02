import ctypes, time, importlib.util
from ctypes import wintypes as wt
from PIL import Image
u32=ctypes.windll.user32; g32=ctypes.windll.gdi32; k32=ctypes.windll.kernel32
H=None

def find_pr():
    res=[]
    WNDENUMPROC=ctypes.WINFUNCTYPE(wt.BOOL, wt.HWND, wt.LPARAM)
    def cb(h,l):
        n=u32.GetWindowTextLengthW(h)
        if n>0:
            b=ctypes.create_unicode_buffer(n+1)
            u32.GetWindowTextW(h,b,n+1)
            if "Premiere Pro" in b.value:
                r=wt.RECT(); u32.GetWindowRect(h, ctypes.byref(r))
                res.append((h,b.value,r.right-r.left,r.bottom-r.top))
        return True
    u32.EnumWindows(WNDENUMPROC(cb),0)
    return res

def use_best():
    global H
    c=[x for x in find_pr() if x[2]>400 and x[3]>300] or find_pr()
    if not c: raise RuntimeError("no Premiere window")
    c.sort(key=lambda x: -(x[2]*x[3]))
    H=c[0][0]
    return c[0]
OUT=r"C:/Users/Frisk/Documents/Source_Marker_United/_tmp"
_spec=importlib.util.spec_from_file_location("rs", r"C:/Users/Frisk/Documents/Source_Marker_United/tools/pr-ring-scan.py")
rs=importlib.util.module_from_spec(_spec); _spec.loader.exec_module(rs)

class BIH(ctypes.Structure):
    _fields_=[("biSize",wt.DWORD),("biWidth",ctypes.c_long),("biHeight",ctypes.c_long),("biPlanes",wt.WORD),("biBitCount",wt.WORD),("biCompression",wt.DWORD),("biSizeImage",wt.DWORD),("biXPelsPerMeter",ctypes.c_long),("biYPelsPerMeter",ctypes.c_long),("biClrUsed",wt.DWORD),("biClrImportant",wt.DWORD)]

def rect():
    r=wt.RECT(); u32.GetWindowRect(H, ctypes.byref(r))
    return r.left, r.top, r.right-r.left, r.bottom-r.top

def capture(name):
    _,_,W,HT=rect()
    hdc=u32.GetWindowDC(H); mem=g32.CreateCompatibleDC(hdc)
    bmp=g32.CreateCompatibleBitmap(hdc,W,HT); old=g32.SelectObject(mem,bmp)
    u32.PrintWindow(H,mem,2)
    bi=BIH(); bi.biSize=ctypes.sizeof(BIH); bi.biWidth=W; bi.biHeight=-HT; bi.biPlanes=1; bi.biBitCount=32; bi.biCompression=0
    buf=ctypes.create_string_buffer(W*HT*4)
    g32.GetDIBits(mem,bmp,0,HT,buf,ctypes.byref(bi),0)
    p=OUT+"/"+name
    Image.frombuffer("RGBA",(W,HT),buf,"raw","BGRA",0,1).convert("RGB").save(p)
    g32.SelectObject(mem,old); g32.DeleteObject(bmp); g32.DeleteDC(mem); u32.ReleaseDC(H,hdc)
    return p

def force_fg(h):
    fg=u32.GetForegroundWindow()
    if fg==h: return True
    tc=k32.GetCurrentThreadId(); tf=u32.GetWindowThreadProcessId(fg,None) if fg else 0; tt=u32.GetWindowThreadProcessId(h,None)
    for t in (tf,tt):
        if t: u32.AttachThreadInput(tc,t,True)
    u32.SetForegroundWindow(h)
    for t in (tf,tt):
        if t: u32.AttachThreadInput(tc,t,False)
    time.sleep(0.35); return u32.GetForegroundWindow()==h

def geom(tag):
    """返回 (L,R,W,n,y)。首次调用扫描全窗口取跨度最大的候选（全片时就是概览条），之后复用该行。"""
    p=capture(tag)
    _,_,W,HT=rect()
    if geom.y is None:
        best=None
        lo, hi = int(HT*0.86), int(HT*0.96)
        for y1 in range(hi, lo, -1):
            r=rs.rings(p, y1, y1+2)
            if r and r[3]>=2 and (r[2]-r[1])>8:
                if best is None or (r[2]-r[1]) > (best[2]-best[1]):
                    best=r
        if best is None: return None
        geom.y=best[0]
        print("  [geom] bar row =", geom.y)
    r=rs.rings(p, geom.y-4, geom.y+4)
    if not r: return None
    y,l,rr,n=r
    return (l,rr,rr-l,n,y)
geom.y=None

def _pt():
    return rect()

def drag(xw, dx, steps=12, hold=0.05, yrow=None):
    """xw / yrow 是窗口局部位图坐标；自动换算成屏幕坐标。"""
    wx,wy,_,_=rect()
    x0=wx+xw; y0=wy+(yrow if yrow is not None else drag.y)
    u32.SetCursorPos(int(x0), int(y0)); time.sleep(0.2)
    u32.mouse_event(0x0002,0,0,0,0); time.sleep(0.18)
    for i in range(1,steps+1):
        u32.SetCursorPos(int(x0+dx*i/steps), int(y0)); time.sleep(hold)
    time.sleep(0.15)
    u32.mouse_event(0x0004,0,0,0,0); time.sleep(0.45)
drag.y=815

def click(xw, yw, n=1):
    wx,wy,_,_=rect()
    u32.SetCursorPos(int(wx+xw), int(wy+yw)); time.sleep(0.2)
    for _ in range(n):
        u32.mouse_event(0x0002,0,0,0,0); time.sleep(0.05)
        u32.mouse_event(0x0004,0,0,0,0); time.sleep(0.12)

VK={"0":0x30,"1":0x31,"2":0x32,"3":0x33,"4":0x34,"5":0x35,"6":0x36,"7":0x37,"8":0x38,"9":0x39,":":0xBA}
def key(vk, shift=False):
    if shift: u32.keybd_event(0x10,0,0,0)
    u32.keybd_event(vk,0,0,0); time.sleep(0.03)
    u32.keybd_event(vk,0,2,0); time.sleep(0.03)
    if shift: u32.keybd_event(0x10,0,2,0)

def typ(s):
    for ch in s: key(VK[ch], shift=(ch==":"))

def goto_tc(tc, clickxy=(57,764)):
    click(clickxy[0], clickxy[1], 2); time.sleep(0.7)
    u32.keybd_event(0x11,0,0,0); key(0x41); u32.keybd_event(0x11,0,2,0); time.sleep(0.2)
    typ(tc); time.sleep(0.4); key(0x0D); time.sleep(1.2)

def reset_full(tag="rf"):
    """把可见范围复位到全片：右端拖到不再动，再左端拖到不再动。"""
    g=geom(tag+"0.png"); drag.y=g[4]
    for k in range(10):
        prev=g[1]; drag(g[1], 200); g=geom(tag+"r%d.png"%k)
        if abs(g[1]-prev) < 1.0: break
    for k in range(10):
        prev=g[0]; drag(g[0], -200); g=geom(tag+"l%d.png"%k)
        if abs(g[0]-prev) < 1.0: break
    return g

geom.xleft=28.0
geom.xright=1450.5

def run_steps(x0, dx, n, prefix, yrow, hold=0.10, gap=0.09):
    rows=[]
    wx,wy,_,_=rect()
    u32.SetCursorPos(int(wx+x0), int(wy+yrow)); time.sleep(0.25)
    u32.mouse_event(0x0002,0,0,0,0); time.sleep(0.2)
    for i in range(1,n+1):
        u32.SetCursorPos(int(wx+x0+dx*i), int(wy+yrow)); time.sleep(hold); time.sleep(gap)
        gg=geom("%s%d.png"%(prefix,i))
        rows.append(("%s%d"%(prefix,i),)+(gg[:4] if gg else (None,)*4))
    u32.mouse_event(0x0004,0,0,0,0); time.sleep(0.5)
    return rows

def dump(rows, first=None):
    prev=None
    if first:
        print(first)
    for name,l,r,w,n in rows:
        if l is None: print(name,"MISS"); continue
        if prev: print("%s,%.1f,%.1f,%.1f,%d,%+.1f,%+.1f,%+.1f" % (name,l,r,w,n,l-prev[0],r-prev[1],w-prev[2]))
        else: print("%s,%.1f,%.1f,%.1f,%d,,," % (name,l,r,w,n))
        prev=(l,r,w)
