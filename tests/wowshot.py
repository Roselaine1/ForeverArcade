# Draws the mocked WoW UI (tests/wowmock.lua) to a PNG, close to how the client would:
# textures from the addon folder with tex coords, vertex colour, alpha and ADD blending,
# colour textures, font strings, and the emulator's mask strips. Built-in WoW art (not in
# the repo) is drawn as a faint grey box.
import os, re
import numpy as np
from PIL import Image, ImageDraw, ImageFont
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..')
FONT = '/usr/share/fonts/truetype/dejavu/DejaVuSansCondensed-Bold.ttf'
FONT_PLAIN = '/usr/share/fonts/truetype/dejavu/DejaVuSansCondensed.ttf'
STRATA = ['BACKGROUND', 'LOW', 'MEDIUM', 'HIGH', 'DIALOG', 'FULLSCREEN', 'FULLSCREEN_DIALOG', 'TOOLTIP']
LAYERS = ['BACKGROUND', 'BORDER', 'ARTWORK', 'OVERLAY', 'HIGHLIGHT']
_cache = {}
DATA = None   # folder holding converter-made addons, for their textures (covers)


def _load(path):
    if path in _cache: return _cache[path]
    p = str(path).replace('\\', '/')
    m = re.match(r'(?i)interface/addons/foreverarcade/(.*)', p)
    im = None
    m2 = re.match(r'(?i)interface/addons/([^/]+)/(.*)', p)
    if not m and m2 and DATA:                      # converter-made addons (letter packs, covers)
        m, base = m2, os.path.join(DATA, m2.group(1), m2.group(2))
    elif m:
        base = os.path.join(ROOT, m.group(1))
    if m:
        for ext in ('', '.tga', '.png'):
            if os.path.isfile(base + ext):
                im = Image.open(base + ext).convert('RGBA'); break
    _cache[path] = im
    return im


def _owner(o):
    while o is not None and o._kind in ('Texture', 'FontString'):
        o = o._parent
    return o


def _key(L, o):
    f = _owner(o)
    strata = STRATA.index(str(f.GetFrameStrata(f))) if f is not None and str(f.GetFrameStrata(f)) in STRATA else 2
    level = f.GetFrameLevel(f) if f is not None else 0
    layer = LAYERS.index(str(o._layer)) if str(o._layer) in LAYERS else 2
    return (strata, level, layer, o._sub or 0, o._order)


def _colour_runs(s, base):
    # split "|cffRRGGBBtext|r" into (text, rgb) runs
    runs, cur, i = [], base, 0
    for m in re.finditer(r'\|c([0-9a-fA-F]{8})|\|r', s):
        if m.start() > i: runs.append((s[i:m.start()], cur))
        cur = tuple(int(m.group(1)[k:k + 2], 16) / 255 for k in (2, 4, 6)) if m.group(1) else base
        i = m.end()
    if i < len(s): runs.append((s[i:], cur))
    return runs


def render(L, path=None, region=None, bg=(46, 52, 64)):
    G = L.globals()
    M = G.MOCK
    pw, ph = int(M.screen.pw), int(M.screen.ph)
    canvas = Image.new('RGBA', (pw, ph), bg + (255,))
    items = [t for t in M.textures.values()] + [f for f in M.fonts.values()]
    items = [o for o in items if o.IsVisible(o) and o._layer != 'HIGHLIGHT']
    items.sort(key=lambda o: _key(L, o))
    for o in items:
        r = M.rect(o)
        if r is None: continue
        left, bottom, w, h = r
        x0, y0 = left, ph - (bottom + h)
        alpha = float(o.GetEffectiveAlpha(o))
        if o._kind == 'FontString':
            _text(canvas, o, x0, y0, w, h, alpha, float(_owner(o).GetEffectiveScale(_owner(o))) * ph / 768)
            continue
        X0, Y0, X1, Y1 = round(x0), round(y0), round(x0 + w), round(y0 + h)
        if X1 <= X0 or Y1 <= Y0 or X1 < 0 or Y1 < 0 or X0 > pw or Y0 > ph: continue
        vc = o._vc
        vcol = (float(vc[1]), float(vc[2]), float(vc[3]), float(vc[4] or 1)) if vc else (1, 1, 1, 1)
        tex = o._tex
        if o._color is not None:
            c = o._color
            col = np.array([float(c[1]), float(c[2]), float(c[3])]) * np.array(vcol[:3])
            a = float(c[4] or 1) * vcol[3] * alpha
            patch = Image.new('RGBA', (X1 - X0, Y1 - Y0), tuple(int(v * 255) for v in col) + (int(a * 255),))
        elif tex and 'masks' in str(tex):
            tc = o._tc
            if not tc: continue
            m = int(round(float(tc[3]) * 1024 - 1)) // 4
            arr = np.zeros((1, 8, 4), np.uint8)
            for k in range(8):
                if (m >> (7 - k)) & 1:
                    arr[0, k] = [int(vcol[0] * 255), int(vcol[1] * 255), int(vcol[2] * 255), int(255 * alpha)]
            patch = Image.fromarray(arr).resize((X1 - X0, Y1 - Y0), Image.NEAREST)
        elif tex:
            im = _load(tex)
            if im is None:
                patch = Image.new('RGBA', (X1 - X0, Y1 - Y0), (128, 128, 128, int(60 * alpha)))
            else:
                tc = o._tc
                l, rr, t, b = (float(tc[1]), float(tc[2]), float(tc[3]), float(tc[4])) if tc else (0, 1, 0, 1)
                W, H = im.size
                fx, fy = rr < l, b < t
                box = (round(min(l, rr) * W), round(min(t, b) * H), round(max(l, rr) * W), round(max(t, b) * H))
                if box[2] <= box[0] or box[3] <= box[1]: continue
                crop = im.crop(box)
                if fx: crop = crop.transpose(Image.FLIP_LEFT_RIGHT)
                if fy: crop = crop.transpose(Image.FLIP_TOP_BOTTOM)
                filt = Image.NEAREST if str(o._filter) == 'NEAREST' else Image.BILINEAR
                patch = crop.resize((X1 - X0, Y1 - Y0), filt)
                if o._rot:   # SetRotation: counter-clockwise about the centre
                    import math
                    patch = patch.rotate(math.degrees(float(o._rot)), resample=Image.BICUBIC)
                a = np.asarray(patch).astype(np.float32)
                a[..., :3] *= np.array(vcol[:3]); a[..., 3] *= vcol[3] * alpha
                patch = Image.fromarray(a.clip(0, 255).astype(np.uint8))
        else:
            continue
        if str(o._blend) == 'ADD':
            base = canvas.crop((X0, Y0, X1, Y1))
            p = np.asarray(patch).astype(np.float32)
            b_ = np.asarray(base).astype(np.float32)
            b_[..., :3] = (b_[..., :3] + p[..., :3] * p[..., 3:4] / 255).clip(0, 255)
            canvas.paste(Image.fromarray(b_.astype(np.uint8)), (X0, Y0))
        else:
            canvas.alpha_composite(patch, (max(0, X0), max(0, Y0)),
                                   (max(0, -X0), max(0, -Y0)))
    if region: canvas = canvas.crop(region)
    if path: canvas.convert('RGB').save(path)
    return canvas


def _text(canvas, o, x0, y0, w, h, alpha, k):
    s = o._text
    if s is None or str(s) == '': return
    s = str(s)
    size = float(o._font[2]) if o._font else 12.0
    px = max(6, round(size * k))
    font = ImageFont.truetype(FONT if (o._font and 'FRIZ' in str(o._font[1]).upper()) or True else FONT_PLAIN, px)
    tc = o._tcol
    base = (float(tc[1]), float(tc[2]), float(tc[3])) if tc else (1, 0.82, 0)
    a = (float(tc[4]) if tc and tc[4] is not None else 1) * alpha
    d = ImageDraw.Draw(canvas)
    lines = s.split('\n')
    lh = px * 1.15
    total = lh * len(lines)
    y = y0 + max(0, (h - total) / 2)
    for line in lines:
        runs = _colour_runs(line, base)
        width = sum(d.textlength(t, font=font) for t, _ in runs)
        j = str(o._justH or 'CENTER')
        x = x0 if j == 'LEFT' else (x0 + w - width if j == 'RIGHT' else x0 + (w - width) / 2)
        for t, c in runs:
            if o._shadow:
                sc = o._shadow; so = o._shadowOff or [None, 1, -1]
                d.text((x + float(so[1]) * k, y - float(so[2]) * k), t, font=font,
                       fill=tuple(int(float(sc[i]) * 255) for i in (1, 2, 3)) + (int(float(sc[4] or 1) * a * 255),))
            d.text((x, y), t, font=font, fill=tuple(int(v * 255) for v in c) + (int(a * 255),))
            x += d.textlength(t, font=font)
        y += lh
