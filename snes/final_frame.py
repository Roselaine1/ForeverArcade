# Runs N frames, then compares the final screen with the reference (for tests that end on a result page).
import sys, os, numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(__file__))
from run_rom import machine, screen
n = int(sys.argv[1])
for sfc in sys.argv[2:]:
    ref = np.array(Image.open(os.path.splitext(sfc)[0] + '.png').convert('RGB')).astype(int)
    L, FA, snes = machine(sfc)
    for f in range(n): snes.frame(f >= n - 2)
    img = screen(L, snes).astype(int)
    h = min(224, ref.shape[0])
    print('%-24s %.3f' % (os.path.basename(sfc), (np.abs(img[:h] - ref[:h, :256]).max(2) <= 16).mean()))
