# Compares a mixdown with a reference render (timing, pitch, loudness, spectrum), aligned by first sound.
# usage: python3 tests/cmp_audio.py mine.wav reference.wav   (both 32 kHz)
import sys, numpy as np, soundfile as sf
from scipy.signal import stft, correlate
a, ra = sf.read(sys.argv[1]); b, rb = sf.read(sys.argv[2])
if a.ndim > 1: a = a.mean(1)
if b.ndim > 1: b = b.mean(1)
R = 32000
def env(x):
    f, t, Z = stft(x, R, nperseg=2048, noverlap=2048 - 256)
    S = np.abs(Z)
    flux = np.maximum(0, np.diff(np.log1p(1000 * S), axis=1)).sum(0)
    return f, t[1:], S[:, 1:], flux
fa, ta, Sa, fla = env(a); fb, tb, Sb, flb = env(b)
hop = 256 / R
# align by the first sound in each (the music repeats, so cross-correlation can lock onto the wrong bar)
def first(S): l = S.max(0); return int(np.argmax(l > 0.05 * l.max()))
lag = first(Sb) - first(Sa)
print('alignment: reference is %.3f s later than mine' % (lag * hop))
def peaks(fl, t):
    th = fl.mean() + 1.5 * fl.std()
    idx = [i for i in range(1, len(fl) - 1) if fl[i] > th and fl[i] >= fl[i - 1] and fl[i] >= fl[i + 1]]
    out = []
    for i in idx:
        if not out or t[i] - out[-1] > 0.06: out.append(t[i])
    return np.array(out)
pa, pb = peaks(fla, ta) + lag * hop, peaks(flb, tb)
end = min(pa.max(), pb.max()) - 0.5
pa2, pb2 = pa[(pa > 0.5) & (pa < end)], pb[(pb > 0.5) & (pb < end)]
m = np.array([np.min(np.abs(pb2 - x)) for x in pa2])
m2 = np.array([np.min(np.abs(pa2 - x)) for x in pb2])
print('onsets: mine %d ref %d; mine with a ref onset within 30 ms: %.0f%%, ref with mine: %.0f%% (median gap %.1f ms)' % (
    len(pa2), len(pb2), 100 * np.mean(m < 0.03), 100 * np.mean(m2 < 0.03), 1000 * np.median(m)))
# pitch: chroma-like compare of the spectral peak where both are loud
band = (fa > 80) & (fa < 3000)
pk_a = fa[band][np.argmax(Sa[band], axis=0)]; pk_b = fb[band][np.argmax(Sb[band], axis=0)]
la = Sa[band].max(0); lb = Sb[band].max(0)
d = []
for i in range(len(pk_a)):
    j = i + lag
    if 0 <= j < len(pk_b) and la[i] > 0.25 * la.max() and lb[j] > 0.25 * lb.max():
        d.append(12 * np.log2(pk_a[i] / pk_b[j]))
d = np.array(d)
print('pitch: %d loud frames; same note (within 0.5 semitone): %.0f%%, an octave apart: %.0f%%' % (len(d), 100 * np.mean(np.abs(d) < 0.5), 100 * np.mean(np.abs(np.abs(d) - 12) < 0.5)))
# loudness over time (1 s windows), aligned
sa = int(max(0, -lag) * 256); sb = int(max(0, lag) * 256)
n = min(len(a) - sa, len(b) - sb)
w = R
ra_ = [np.sqrt(np.mean(a[sa + k:sa + k + w] ** 2)) for k in range(0, n - w, w)]
rb_ = [np.sqrt(np.mean(b[sb + k:sb + k + w] ** 2)) for k in range(0, n - w, w)]
ratio = 20 * np.log10((np.array(ra_) + 1e-9) / (np.array(rb_) + 1e-9))
print('loudness per second, mine vs ref (dB): median %.1f, range %.1f..%.1f' % (np.median(ratio), ratio.min(), ratio.max()))
# spectral similarity of aligned log-spectra
Sa_, Sb_ = np.log1p(1000 * Sa[:, max(0, -lag):]), np.log1p(1000 * Sb[:, max(0, lag):])
k = min(Sa_.shape[1], Sb_.shape[1])
num = (Sa_[:, :k] * Sb_[:, :k]).sum(0); den = np.sqrt((Sa_[:, :k] ** 2).sum(0) * (Sb_[:, :k] ** 2).sum(0)) + 1e-9
print('spectral similarity (cosine, aligned frames): median %.2f' % np.median(num / den))
# signed onset offsets over time (mine - ref) using nearest ref onset
sg = np.array([x - pb2[np.argmin(np.abs(pb2 - x))] for x in pa2])
q = len(sg) // 4
print('signed onset offset (ms) by quarter of the clip:', ['%.0f' % (1000 * np.median(sg[i * q:(i + 1) * q])) for i in range(4)])
print('first->last onset span: mine %.3f s, ref %.3f s' % (pa2[-1] - pa2[0], pb2[-1] - pb2[0]))
