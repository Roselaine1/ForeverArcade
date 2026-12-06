import sys, os, numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(__file__))
from compare import compare
p, n, out = sys.argv[1], int(sys.argv[2]), sys.argv[3]
m, mine, ref, mapping = compare(p, n)
inv = np.zeros((64, 3), np.uint8)
for k, c in mapping.items(): inv[k] = [(c >> 16) & 255, (c >> 8) & 255, c & 255]
a = inv[mine]
W = Image.new('RGB', (512 + 256, 240))
W.paste(Image.fromarray(a), (0, 0)); W.paste(Image.fromarray(ref), (256, 0))
d = (np.abs(a.astype(int) - ref.astype(int)).sum(2) > 0).astype(np.uint8) * 255
W.paste(Image.fromarray(d).convert('RGB'), (512, 0))
W.save(out)
