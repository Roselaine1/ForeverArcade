# Generates Forever Arcade's tone library: band-limited NES-style pulse and triangle waves at every
# semitone, and NES LFSR noise at all 16 rates in both modes, at 4 loudness levels.
# Notes: MIDI numbers. Files: p<duty>_<midi>_<level>.ogg, t_<midi>.ogg, n<mode>_<period>_<level>.ogg
import sys, os, numpy as np, soundfile as sf
OUT = sys.argv[1]
SR, DUR = 22050, 2.0
N = int(SR * DUR)
PULSE_NOTES = range(24, 109)   # C1 .. C8
TRI_NOTES = range(12, 109)
LEVELS = {1: 3, 2: 7, 3: 11, 4: 15}  # representative NES volumes for each loudness level
CPU = 1789773
NOISE = [4, 8, 16, 32, 64, 96, 128, 160, 202, 254, 380, 508, 762, 1016, 2034, 4068]
TABLE = 4096
def bandlimit(period_table, freq):
    spec = np.fft.rfft(period_table)
    maxh = int((SR / 2 * 0.9) // freq)
    spec[maxh + 1:] = 0
    spec[0] = 0  # remove DC
    return np.fft.irfft(spec, len(period_table))
def render_table(tbl, freq):
    ph = (np.arange(N) * freq / SR) % 1.0
    x = ph * TABLE
    i = x.astype(int); f = x - i
    return tbl[i] * (1 - f) + tbl[(i + 1) % TABLE] * f
def envelope(sig):
    a = int(0.002 * SR); r = int(0.02 * SR)
    sig[:a] *= np.linspace(0, 1, a); sig[-r:] *= np.linspace(1, 0, r)
    return sig
def save(name, sig):
    sf.write(os.path.join(OUT, name + '.ogg'), envelope(sig).astype(np.float32), SR, format='OGG', subtype='VORBIS', compression_level=0.75)
def midi_freq(m): return 440.0 * 2 ** ((m - 69) / 12)
count = 0
duties = {0: 0.125, 1: 0.25, 2: 0.5}
for d, frac in duties.items():
    base = np.where(np.arange(TABLE) < frac * TABLE, 1.0, -1.0)
    for m in PULSE_NOTES:
        f = midi_freq(m)
        tbl = bandlimit(base, f)
        tbl /= max(1e-9, np.abs(tbl).max())
        wave = render_table(tbl, f)
        for q, vol in LEVELS.items():
            save('p%d_%d_%d' % (d, m, q), wave * 0.11 * vol / 15); count += 1
steps = np.concatenate([np.arange(15, -1, -1), np.arange(0, 16)])  # NES 32-step triangle
tri = np.repeat(steps, TABLE // 32).astype(float); tri = (tri - 7.5) / 7.5
for m in TRI_NOTES:
    f = midi_freq(m)
    tbl = bandlimit(tri, f); tbl /= max(1e-9, np.abs(tbl).max())
    save('t_%d' % m, render_table(tbl, f) * 0.15); count += 1
def lfsr(mode):
    reg, out = 1, []
    tap = 6 if mode else 1
    for _ in range(32767 if mode == 0 else 93):
        out.append(1.0 if reg & 1 == 0 else -1.0)
        fb = (reg & 1) ^ ((reg >> tap) & 1)
        reg = (reg >> 1) | (fb << 14)
    return np.array(out)
for mode in (0, 1):
    seq = lfsr(mode)
    for pi, period in enumerate(NOISE):
        rate = CPU / period
        # box-filter the high-rate LFSR output down to SR
        t = np.arange(N + 1) / SR * rate
        cum = np.concatenate([[0], np.cumsum(np.tile(seq, int(np.ceil(t[-1] / len(seq))) + 1))])
        idx = t.astype(int); frac = t - idx
        c = cum[idx] + frac * (cum[idx + 1] - cum[idx])
        sig = np.diff(c) / np.maximum(np.diff(t), 1e-9)
        sig -= sig.mean()
        sig /= max(1e-9, np.abs(sig).max())
        for q, vol in LEVELS.items():
            save('n%d_%d_%d' % (mode, pi, q), sig * 0.09 * vol / 15); count += 1
print('files:', count)
