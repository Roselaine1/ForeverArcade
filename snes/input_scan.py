# Controller-driven tests: hold a button and report the best reference match over time.
import sys, os, glob, numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(__file__))
from run_rom import machine, screen
sfc, btn, frames = sys.argv[1], sys.argv[2], int(sys.argv[3])
base = os.path.splitext(os.path.basename(sfc))[0]
ref = np.array(Image.open(os.path.splitext(sfc)[0] + '.png').convert('RGB')).astype(int)
if ref.shape[1] == 512: ref = ref[::2, ::2] if ref.shape[0] >= 448 else ref[:, ::2]
L, FA, snes = machine(sfc)
for f in range(60): snes.frame(False)
best, bf, bimg = 0, 0, None
mask = 0
for b in btn.split('+'): mask |= FA.SBTN[b]
for f in range(frames):
    snes.setButtons(mask, 0)
    snes.frame(True)
    img = screen(L, snes).astype(int)
    h = min(ref.shape[0], img.shape[0])
    m = (np.abs(img[:h] - ref[:h, :256]).max(2) <= 16).mean()
    if m > best: best, bf, bimg = m, f, img
print('%-24s hold %s: best %.3f after %d frames' % (base, btn, best, bf))
Image.fromarray(np.concatenate([bimg[:h], ref[:h, :256]], 1).astype(np.uint8)).save('/tmp/snes_out/scan_%s.png' % base)
