# Synthesizes the launch video's soundtrack: soft background music + UI sound effects, timed to stage.html.
# python3 audio.py out.wav
import sys
import numpy as np
from scipy.signal import butter, sosfilt, fftconvolve
from scipy.io import wavfile

SR, DUR = 48000, 30.0
N = int(SR * DUR)
rng = np.random.default_rng(7)
t_all = np.arange(N) / SR

T = dict(rise=1.7, open=3.1, s0=4.2, dot0=5.25, close1=6.2, click1=7.4, wclose=9.4, dot1=10.05, click2=11.4,
         cmdq=13.2, dot2=13.75, open2=15.2, s1=16.3, dots=17.35, s2=18.9, dockAway=19.8, s3=21.4, dockBack=22.2,
         close2=23.3, end=24.4)

def hz(m): return 440 * 2 ** ((m - 69) / 12)
def env(n, a, r, curve=4.0):
    x = np.arange(n) / SR
    e = np.minimum(1, x / max(a, 1e-4)) * np.exp(-curve * np.maximum(0, x - a) / max(r, 1e-4))
    return e
def lp(x, f, o=2): return sosfilt(butter(o, f, 'low', fs=SR, output='sos'), x)
def hp(x, f, o=2): return sosfilt(butter(o, f, 'high', fs=SR, output='sos'), x)
def bp(x, lo, hi, o=2): return sosfilt(butter(o, [lo, hi], 'band', fs=SR, output='sos'), x)
def add(buf, sig, at, gain=1.0, pan=0.0):
    i = int(at * SR)
    if i >= N: return
    sig = sig[: N - i]
    l, r = np.cos((pan + 1) * np.pi / 4), np.sin((pan + 1) * np.pi / 4)
    buf[i:i + len(sig), 0] += sig * gain * l * 1.414
    buf[i:i + len(sig), 1] += sig * gain * r * 1.414
def reverb(x, secs=2.2, mix=.25, tone=5000):
    n = int(SR * secs)
    ir = rng.standard_normal((n, 2)) * np.exp(-np.arange(n) / SR * 6.5 / secs)[:, None]
    ir[:, 0] = lp(ir[:, 0], tone); ir[:, 1] = lp(ir[:, 1], tone)
    wet = np.stack([fftconvolve(x[:, c], ir[:, c])[: len(x)] for c in range(2)], 1)
    wet *= np.sqrt((x ** 2).mean() / max((wet ** 2).mean(), 1e-12))
    return x * (1 - mix) + wet * mix

# ---------------- music ----------------
BPM = 90.0; beat = 60 / BPM; bar = beat * 4
music = np.zeros((N, 2))
# Fmaj9 → Am7 → Dm9 → Bbmaj7, gentle and warm
CH = [[53, 60, 64, 67, 69], [57, 60, 64, 67, 71], [50, 57, 60, 64, 65], [46, 57, 62, 65, 69]]
ROOT = [41, 45, 38, 46]

def pad_note(m, dur, det=0.0):
    n = int(dur * SR); x = np.arange(n) / SR
    s = np.zeros(n)
    for d, g in ((-0.1 + det, .6), (det, 1), (0.09 + det, .6)):
        f = hz(m + d)
        s += g * (np.sin(2 * np.pi * f * x) + .3 * np.sin(2 * np.pi * 2 * f * x) + .12 * np.sin(2 * np.pi * 3 * f * x) + .05 * np.sin(2 * np.pi * 4 * f * x))
    s *= 1 + .25 * np.sin(2 * np.pi * .35 * x + m)    # slow movement
    a = min(.9, dur / 3); e = np.minimum(1, x / a) * np.minimum(1, (dur - x) / .9).clip(0)
    return s * e / 3

def pluck(m, dur=1.1):
    n = int(dur * SR); x = np.arange(n) / SR; f = hz(m) * (1 + rng.normal(0, .0007))
    idx = 1.6 * np.exp(-x * 7)                       # FM electric-piano: bright attack, mellow tail
    s = np.sin(2 * np.pi * f * x + idx * np.sin(2 * np.pi * f * x)) + .15 * np.sin(2 * np.pi * f * .5 * x)
    s = lp(s, 3200)
    return s * env(n, .006, dur, 4.0)

def kick():
    n = int(.35 * SR); x = np.arange(n) / SR
    f = 46 + 70 * np.exp(-x * 30)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * env(n, .002, .35, 7)

def shaker():
    n = int(.09 * SR); x = np.arange(n) / SR
    return bp(rng.standard_normal(n), 3500, 9000) * np.minimum(1, x / .02) * np.exp(-x * 45)

def hat():
    n = int(.06 * SR)
    return hp(rng.standard_normal(n), 7000) * env(n, .001, .06, 9)

start = 0.0
nbars = int(DUR / bar) + 1
ARP = [0, 2, 3, 4, 3, 2, 1, 2]
END = T['end']
for b in range(nbars):
    t0 = start + b * bar
    if t0 >= END - .1: break
    c = CH[b % 4]
    for m in c[1:]:
        add(music, pad_note(m, bar + .6, -.03), t0, .08, pan=-.6)
        add(music, pad_note(m, bar + .6, .03), t0, .08, pan=.6)
    add(music, pad_note(ROOT[b % 4] - 12, bar + .3) * 1.4, t0, .16)
    if t0 >= 1.6:   # arp + drums come in when the Mac appears
        lift = 1.0 if t0 < 15 else 1.15                  # small lift in the second half
        for k in range(8):
            if t0 + k * beat / 2 > END - .15: break
            v = (.075 if k % 2 == 0 else .05) * rng.uniform(.8, 1.1) * lift
            add(music, pluck(c[ARP[k]] + 12), t0 + k * beat / 2 + rng.normal(0, .008), v, pan=(-.5 if k % 2 else .5))
        for k in (0, 2):
            if t0 + k * beat < END - .15: add(music, kick(), t0 + k * beat, .3)
        for k in range(8):
            if t0 + k * beat / 2 > END - .15: break
            add(music, shaker(), t0 + k * beat / 2 + .01, (.035 if k % 2 else .02) * rng.uniform(.8, 1.1), pan=.3)
# landing: resolved Fmaj9 swell on the end card, decaying to silence
for m in (41, 53, 60, 64, 67, 69, 72):
    add(music, pad_note(m, 5.4, -.03), END, .1, pan=-.5); add(music, pad_note(m, 5.4, .03), END, .1, pan=.5)
for k, m in enumerate((65, 69, 72, 76, 79)):
    add(music, pluck(m + 12, 2.5), END + .05 + k * .09, .06, pan=-.4 + k * .2)
add(music, kick(), END, .3)
# gentle shimmer in the second half
for b in range(nbars):
    t0 = start + b * bar
    if 15 <= t0 < END - .5:
        for k in range(4):
            add(music, pluck(CH[b % 4][ARP[k * 2 + 1]] + 24, .7), t0 + k * beat + beat / 4, .022, pan=.6 - k * .4)
music = hp(music.T, 60).T  # keep the low end clean
music = reverb(music, 2.8, .32, 5200)
fade = np.ones(N)
fade[: int(1.2 * SR)] = np.linspace(0, 1, int(1.2 * SR)) ** 2
fo = int(1.0 * SR); fade[-fo:] = np.linspace(1, 0, fo) ** 1.5
music *= fade[:, None]

# ---------------- sound effects ----------------
sfx = np.zeros((N, 2))
def click():
    n = int(.04 * SR); x = np.arange(n) / SR; v = rng.uniform(.95, 1.05)
    s = bp(rng.standard_normal(n), 2500, 7500) * env(n, .0004, .006, 6) * .7
    s += np.sin(2 * np.pi * 3400 * v * x) * env(n, .0004, .01, 6) * .35 + np.sin(2 * np.pi * 900 * v * x) * env(n, .0008, .018, 6) * .25
    return s
def toggle(up=True):
    n = int(.12 * SR); x = np.arange(n) / SR
    f = 1320 if up else 880
    c = click(); c = np.pad(c, (0, n - len(c)))
    return np.sin(2 * np.pi * f * x) * env(n, .002, .04, 6) * .22 + c
def pop(open_=True):
    n = int(.22 * SR); x = np.arange(n) / SR
    f = (260 + 180 * np.exp(-x * 25)) if open_ else (380 - 160 * np.minimum(1, x / .1))
    s = np.sin(2 * np.pi * np.cumsum(f) / SR) * env(n, .003, .12, 6)
    s += bp(rng.standard_normal(n), 1500, 6000) * env(n, .01, .15, 6) * .12
    return s
def plip(pitch=1.0):
    n = int(.07 * SR); x = np.arange(n) / SR
    f = 1800 * pitch
    s = np.sin(2 * np.pi * f * x) * env(n, .0008, .025, 6) * .6
    s += bp(rng.standard_normal(n), 3000, 9000) * env(n, .0003, .005, 6) * .6
    return s
def whoosh(dur=.4, up=True):
    n = int(dur * SR); x = np.arange(n) / SR
    brown = np.cumsum(rng.standard_normal(n)); brown -= lp(brown, 40)   # brown noise, DC removed
    brown /= np.abs(brown).max() + 1e-9
    out = np.zeros(n); seg = 512
    for i in range(0, n, seg):
        u = i / n; fc = (300 + 1100 * u) if up else (1400 - 1100 * u)
        out[i:i + seg] = lp(brown[max(0, i - 4096):i + seg], fc, 2)[-len(out[i:i + seg]):]
    out = lp(out, 2200, 4)
    shape = np.sin(np.pi * np.minimum(1, x / dur)) ** 2
    return out * shape / (np.abs(out * shape).max() + 1e-9)
def keythock(p=1.0):
    n = int(.09 * SR); x = np.arange(n) / SR
    s = bp(rng.standard_normal(n), 2000, 7000) * env(n, .0003, .008, 6)
    s += np.sin(2 * np.pi * 2600 * p * x) * env(n, .0003, .008, 6) * .4
    s += np.sin(2 * np.pi * 520 * p * x) * env(n, .001, .03, 6) * .5
    s2 = bp(rng.standard_normal(n), 2500, 6000) * env(n, .0003, .006, 6) * .45   # key release
    d = int(.055 * SR); s[d:] += s2[: n - d]
    return s
def chime(notes, dur=2.2):
    n = int(dur * SR); x = np.arange(n) / SR; s = np.zeros(n)
    for k, m in enumerate(notes):
        f = hz(m); d = int(k * .06 * SR)
        v = (np.sin(2 * np.pi * f * x) + .15 * np.sin(2 * np.pi * 2 * f * x) * np.exp(-x * 5)) * env(n, .01, dur, 4.5)
        s[d:] += v[: n - d] / len(notes)
    return s
def bounce():
    n = int(.09 * SR); x = np.arange(n) / SR
    return np.sin(2 * np.pi * (180 + 60 * np.exp(-x * 30)) * x) * env(n, .002, .06, 6)

DOCK_PAN, MB_PAN = -.15, .45
add(sfx, chime([72, 76, 79, 84], 2.4), .15, .16)
add(sfx, whoosh(.8, True), T['rise'] - .4, .07)
for k in ('open', 'open2'):
    add(sfx, click(), T[k], .5, MB_PAN); add(sfx, pop(True), T[k] + .01, .2, MB_PAN)
for k in ('close1', 'close2'):
    add(sfx, click(), T[k], .45, 0); add(sfx, pop(False), T[k] + .01, .14, MB_PAN)
add(sfx, toggle(True), T['s0'], .5, MB_PAN)
add(sfx, toggle(True), T['s1'], .5, MB_PAN)
add(sfx, toggle(True), T['s2'], .5, MB_PAN)
add(sfx, toggle(False), T['s3'], .5, MB_PAN)
for k in ('dot0', 'dot1', 'dot2'):
    add(sfx, plip(1.0), T[k] + .02, .3, DOCK_PAN)
for i, p in enumerate((1.0, 1.06, 1.12, 1.19)):
    add(sfx, plip(p), T['dots'] + .02 + i * .08, .26 * (1 - i * .12), -.1 + i * .12)
for k in ('click1', 'click2'):
    add(sfx, click(), T[k], .5, DOCK_PAN)
    add(sfx, bounce(), T[k] + .2, .1, DOCK_PAN)
    add(sfx, whoosh(.16, True), T[k] + .5, .06)
add(sfx, click(), T['wclose'], .5, -.3)
add(sfx, whoosh(.15, False), T['wclose'] + .05, .05)

add(sfx, keythock(.9), T['cmdq'] - .11, .6, .1); add(sfx, keythock(1.1), T['cmdq'] - .04, .6, .25)
add(sfx, whoosh(.14, False), T['cmdq'] + .03, .04)
add(sfx, whoosh(.42, False), T['dockAway'], .08)
add(sfx, whoosh(.45, True), T['dockBack'], .08)
add(sfx, whoosh(.6, True), T['end'] - .1, .05)
add(sfx, chime([65, 69, 72, 76, 81], 3.2), T['end'] + .3, .18)
sfx = reverb(sfx, 1.2, .16, 6500)

mix = music * .9 + sfx * .7
mix = np.tanh(mix * 1.1) / np.tanh(1.1)
mix *= .89 / np.abs(mix).max()
wavfile.write(sys.argv[1], SR, (mix * 32767).astype(np.int16))
print('ok', mix.shape, float(np.abs(mix).max()))
