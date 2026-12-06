import sys, os, numpy as np
sys.path.insert(0, os.path.dirname(__file__))
from compare import compare
p, n = sys.argv[1], int(sys.argv[2])
m, mine, ref, mapping = compare(p, n)
inv = np.zeros((64, 3), np.int32)
for k, c in mapping.items(): inv[k] = [(c >> 16) & 255, (c >> 8) & 255, c & 255]
a = inv[mine]
d = (np.abs(a - ref.astype(int)).sum(2) > 0)
rows = d.sum(1)
print('mismatch rows:', [(y, int(r)) for y, r in enumerate(rows) if r][:40])
print('my distinct colour idx:', sorted(set(mine.reshape(-1).tolist())))
