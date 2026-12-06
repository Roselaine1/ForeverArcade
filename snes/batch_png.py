# Runs every test ROM that has a reference screenshot next to it and scores the pixel match.
import sys, os, glob, time
import numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(__file__))
from run_rom import machine, screen
root = sys.argv[1]; frames = int(sys.argv[2]) if len(sys.argv) > 2 else 120
outdir = '/tmp/snes_out'; os.makedirs(outdir, exist_ok=True)
rows = []
for sfc in sorted(glob.glob(root + '/**/*.sfc', recursive=True)):
    d, base = os.path.dirname(sfc), os.path.splitext(os.path.basename(sfc))[0]
    pngs = [p for p in glob.glob(d + '/*.png') if os.path.splitext(os.path.basename(p))[0].lower() == base.lower()]
    if not pngs: continue
    try:
        L, FA, snes = machine(sfc)
        t0 = time.time()
        for f in range(frames): snes.frame(True)
        fps = frames / (time.time() - t0)
        img = screen(L, snes)
    except Exception as e:
        rows.append((base, 'ERROR', str(e).splitlines()[0][:100])); continue
    ref = np.array(Image.open(pngs[0]).convert('RGB')).astype(int)
    if ref.shape[1] == 512:
        ref = (ref[:, 0::2] + ref[:, 1::2]) // 2
        if ref.shape[0] >= 448: ref = ref[::2]
    h = min(ref.shape[0], img.shape[0])
    a, b = img[:h].astype(int), ref[:h, :256].astype(int)
    match = (np.abs(a - b).max(2) <= 16).mean()
    Image.fromarray(np.concatenate([img[:h], ref[:h, :256].astype(np.uint8)], 1)).save('%s/%s.png' % (outdir, base))
    rows.append((base, '%.3f' % match, '%.0f fps' % fps))
for r in rows: print('%-28s %-8s %s' % r)
