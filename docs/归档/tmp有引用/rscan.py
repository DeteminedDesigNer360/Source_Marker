import sys
import numpy as np
from PIL import Image

def scan(path, y0=684, y1=704, thr=100, maxwall=8, gaplo=2, gaphi=14, edge=5):
    a = np.asarray(Image.open(path).convert("L"))
    w = a.shape[1]
    cands = []
    for y in range(y0, y1 + 1):
        row = a[y]
        m = row >= thr
        runs = []
        i = 0
        n = len(row)
        while i < n:
            if m[i]:
                j = i
                while j + 1 < n and m[j + 1]:
                    j += 1
                if j - i + 1 <= maxwall and i >= edge and j <= w - 1 - edge:
                    runs.append((i, j))
                i = j + 1
            else:
                i += 1
        pairs = []
        for k in range(len(runs) - 1):
            a1, b1 = runs[k]
            a2, b2 = runs[k + 1]
            if gaplo <= a2 - b1 <= gaphi:
                pairs.append((a1 + b2) / 2.0)
        if len(pairs) >= 2:
            L, R = pairs[0], pairs[-1]
            if R - L > 5:
                cands.append((L, R))
    if not cands:
        return None
    Ls = sorted(c[0] for c in cands)
    Rs = sorted(c[1] for c in cands)
    L = Ls[len(Ls) // 2]
    R = Rs[len(Rs) // 2]
    return L, R, R - L, len(cands)

for p in sys.argv[1:]:
    r = scan(p)
    if r is None:
        print(p, "NO-RINGS")
    else:
        print("%-22s L=%.1f R=%.1f W=%.1f n=%d" % (p.split("/")[-1].split(chr(92))[-1], r[0], r[1], r[2], r[3]))
