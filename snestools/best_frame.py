# For animated tests: best pixel match against the reference over a range of frames.
import sys, os, glob, numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(__file__))
from run_rom import machine, screen
for sfc in sys.argv[2:]:
    base = os.path.splitext(os.path.basename(sfc))[0]
    ref = [p for p in glob.glob(os.path.dirname(sfc) + '/*.png') if os.path.splitext(os.path.basename(p))[0].lower() == base.lower()][0]
    ref = np.array(Image.open(ref).convert('RGB')).astype(int)
    if ref.shape[1] == 512:
        ref = (ref[:, 0::2] + ref[:, 1::2]) // 2
        if ref.shape[0] >= 448: ref = ref[::2]
    L, FA, snes = machine(sfc)
    best, bf = 0, 0
    for f in range(1, int(sys.argv[1]) + 1):
        snes.frame(True)
        if f % 4 == 0:
            img = screen(L, snes).astype(int)
            h = min(ref.shape[0], img.shape[0])
            m = (np.abs(img[:h] - ref[:h, :256]).max(2) <= 16).mean()
            if m > best: best, bf = m, f
    print('%-28s best match %.3f at frame %d' % (base, best, bf))
