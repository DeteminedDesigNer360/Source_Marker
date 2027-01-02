import sys, time
sys.path.insert(0, r'C:/Users/Frisk/Documents/Source_Marker_United/_tmp')
import prlib as P
P.use_best(); print('fg', P.force_fg(P.H)); time.sleep(0.5)
P.geom.y = 702
X0, X1 = 28.5, 1267.5
def G(t): return P.geom(t)
for n in range(1, 15):
    P.reset_full('H_n%d_rf' % n)
    P.click(648, 688, 1); time.sleep(0.45)
    for i in range(n): P.key(0xBB); time.sleep(0.24)
    time.sleep(0.45)
    g0 = G('H_n%d_pre.png' % n)
    xl = int((X0 + (g0[0] - 6)) / 2) if g0[0] - 6 > X0 else None
    if xl:
        P.click(xl, 702, 1); time.sleep(0.7)
        g1 = G('H_n%d_postL.png' % n)
        dl = g1[0]-g0[0]
    else: dl = None; g1 = g0
    pred = (1239.0 - g0[2]) / (2**n - 1)
    print('n=%2d W=%7.2f pre=(%.1f,%.1f) xl=%s dL=%s  pred=%.2f' % (n, g0[2], g0[0], g0[1], str(xl), str(round(dl,1) if dl is not None else None), pred), flush=True)
P.reset_full('H_end')
print('final', G('H_final.png'))