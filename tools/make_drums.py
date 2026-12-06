# Generic percussion one-shots used to approximate the NES DMC (sample) channel.
import sys, os, numpy as np, soundfile as sf
OUT, SR = sys.argv[1], 22050
rng = np.random.default_rng(7)
def save(name, sig):
    sig = sig / max(1e-9, np.abs(sig).max()) * 0.22
    sig[:40] *= np.linspace(0, 1, 40)
    sf.write(os.path.join(OUT, name + '.ogg'), sig.astype(np.float32), SR, format='OGG', subtype='VORBIS')
t = np.arange(int(SR * 0.35)) / SR
freq = 45 + 90 * np.exp(-t * 28)
kick = np.sin(2 * np.pi * np.cumsum(freq) / SR) * np.exp(-t * 9)
save('d_kick', kick)
t = np.arange(int(SR * 0.25)) / SR
noise = rng.standard_normal(len(t))
snare = (0.75 * noise * np.exp(-t * 18) + 0.5 * np.sin(2 * np.pi * 185 * t) * np.exp(-t * 25))
save('d_snare', snare)
t = np.arange(int(SR * 0.09)) / SR
n = rng.standard_normal(len(t)); hp = np.diff(np.concatenate([[0], n]))
save('d_hat', hp * np.exp(-t * 55))
print('drums ok')
