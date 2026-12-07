# Draws the console deck that the Forever Arcade TV stands on, and its parts, as TGA
# textures (2 texels per design unit, power-of-two sizes), plus UI/ConsoleArt.lua with the
# sizes and layout numbers the Lua code uses. The design is original and generic: plain
# plastic, rubber buttons, a slide switch, controller sockets and a green display.
# Usage: python3 tools/build_console_art.py [output root, default: the repo]
import os, sys, zlib
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
OUT = os.path.join(ROOT, 'Media', 'Console')
T = 2  # texels per design unit

# plastic: front face, top surface (seen from slightly above), and the colour of printed labels
COLOURS = {
    'beige':    dict(face=(178, 170, 148), top=(204, 196, 172), ink=(84, 78, 66)),
    'charcoal': dict(face=(72, 74, 78),    top=(92, 94, 98),    ink=(196, 198, 204)),
    'black':    dict(face=(34, 35, 37),    top=(52, 53, 56),    ink=(176, 178, 184)),
}
# layout numbers shared with UI/Console.lua (design units)
LAYOUT = dict(deckH=92, shadow=8, band=16, groove=80, cap=40, mid=64, radius=10,
              partY=44, labelY=60, displayX=24, displayY=27, slotX=130, slotW=176, cartRest=62,
              spacing=38, overhang=30, below=103, minWidth=600)

PARTS = {}   # name -> (w, h, tw, th)
FILES = []


def pot(n):
    p = 1
    while p < n: p *= 2
    return p


def shade(c, d): return tuple(max(0, min(255, v + d)) for v in c)


def grain(img, name, amount=3.0):
    rng = np.random.default_rng(zlib.crc32(name.encode()))
    a = np.asarray(img).astype(np.float32)
    n = rng.normal(0, amount, a.shape[:2])[..., None]
    a[..., :3] = np.where(a[..., 3:4] > 0, a[..., :3] + n, a[..., :3])
    return Image.fromarray(a.clip(0, 255).astype(np.uint8))


def canvas(w, h): return Image.new('RGBA', (round(w * T), round(h * T)), (0, 0, 0, 0))


def R(*v): return [x * T for x in v]


def save(name, img, w, h):
    tw, th = pot(img.width), pot(img.height)
    full = Image.new('RGBA', (tw, th), (0, 0, 0, 0))
    full.paste(img, (0, 0))
    os.makedirs(OUT, exist_ok=True)
    full.save(os.path.join(OUT, name + '.tga'), compression='tga_rle')
    PARTS[name] = (w, h, tw, th)
    FILES.append(name)


def soft_shadow(size, box, radius, offset, alpha=90, blur=3):
    sh = Image.new('RGBA', size, (0, 0, 0, 0))
    d = ImageDraw.Draw(sh)
    x0, y0, x1, y1 = box
    d.rounded_rectangle((x0 + offset[0], y0 + offset[1], x1 + offset[0], y1 + offset[1]), radius, fill=(0, 0, 0, alpha))
    return sh.filter(ImageFilter.GaussianBlur(blur * T))


def vgrad(w, h, c0, c1):
    a = np.zeros((h, w, 4), np.float32)
    t = np.linspace(0, 1, h)[:, None]
    for k in range(3): a[..., k] = c0[k] + (c1[k] - c0[k]) * t
    a[..., 3] = 255
    return Image.fromarray(a.astype(np.uint8))


def deck(cname, c):
    L = LAYOUT
    W = L['cap'] * 2 + L['mid']
    H = L['deckH'] + L['shadow']
    img = canvas(W, H)
    body = (0, 0, (W - 4) * T, L['deckH'] * T)
    img.alpha_composite(soft_shadow(img.size, body, L['radius'] * T, (3 * T, 5 * T), 110, 2.5))
    mask = Image.new('L', img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(body, L['radius'] * T, fill=255)
    face = vgrad(img.width, img.height, shade(c['face'], 8), shade(c['face'], -14))
    top = vgrad(img.width, L['band'] * T, shade(c['top'], 10), c['top'])
    face.paste(top, (0, 0))
    d = ImageDraw.Draw(face)
    d.line(R(0, L['band'], W, L['band']), fill=shade(c['face'], -30), width=T)          # top edge crease
    d.line(R(0, L['band'] + 1, W, L['band'] + 1), fill=shade(c['face'], 16), width=T)
    d.line(R(0, L['groove'], W, L['groove']), fill=shade(c['face'], -34), width=T)      # groove
    d.line(R(0, L['groove'] + 1, W, L['groove'] + 1), fill=shade(c['face'], 18), width=T)
    d.line(R(0, 0.5, W, 0.5), fill=shade(c['top'], 26), width=T)                         # lit top edge
    body_img = Image.new('RGBA', img.size, (0, 0, 0, 0))
    body_img.paste(face, (0, 0), mask)
    img.alpha_composite(body_img)
    save(cname + '_deck', grain(img, cname + '_deck'), W, H)


def button(cname, c, down):
    w, h = 36, 20
    img = canvas(w, h)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle(R(1, 1, 35, 18), 4 * T, fill=shade(c['face'], -60) + (255,))          # recess
    d.rounded_rectangle(R(1, 1, 35, 2.2), 2 * T, fill=shade(c['face'], -80) + (255,))
    oy = 1.2 if down else 0
    fc = shade(c['face'], -12 if down else 10)
    if not down:
        d.rounded_rectangle(R(3, 3.5 + oy, 33, 17), 3 * T, fill=shade(c['face'], -40) + (255,))  # side
    d.rounded_rectangle(R(3, 3 + oy, 33, 15.5 + oy), 3 * T, fill=fc + (255,))
    d.rounded_rectangle(R(4, 3.6 + oy, 32, 9 + oy), 2.5 * T, fill=shade(fc, 12 if not down else 4) + (255,))
    save('%s_button_%s' % (cname, 'down' if down else 'up'), grain(img, cname + str(down), 2), w, h)


def turbo(cname, c, on):
    w, h = 30, 16
    img = canvas(w, h)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle(R(2, 4, 28, 12), 3 * T, fill=shade(c['face'], -70) + (255,))
    d.rounded_rectangle(R(2, 4, 28, 5.5), 2 * T, fill=shade(c['face'], -90) + (255,))
    kx = 15 if on else 3
    kc = (214, 120, 40) if on else shade(c['top'], 6)
    d.rounded_rectangle(R(kx + 0.6, 1.8, kx + 12.6, 15.2), 2 * T, fill=(0, 0, 0, 80))
    d.rounded_rectangle(R(kx, 1, kx + 12, 14), 2 * T, fill=kc + (255,))
    for i in range(5):
        x = kx + 2.6 + i * 1.7
        d.line(R(x, 3, x, 12), fill=shade(kc, -45) + (255,), width=T)
    save('%s_turbo_%s' % (cname, 'on' if on else 'off'), grain(img, cname + 'turbo' + str(on), 2), w, h)


def port(cname, c):
    w, h = 24, 18
    img = canvas(w, h)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle(R(1, 1, 23, 17), 4 * T, fill=shade(c['face'], -36) + (255,))
    d.rounded_rectangle(R(3, 3, 21, 15), 3 * T, fill=(32, 30, 28, 255))
    d.rounded_rectangle(R(3, 3, 21, 5), 2 * T, fill=(18, 17, 16, 255))
    for i in range(5):
        x = 5.3 + i * 3.2
        d.ellipse(R(x, 8.2, x + 1.6, 9.8), fill=(150, 140, 110, 255))
    save('%s_port' % cname, grain(img, cname + 'port', 1.5), w, h)


def slot(cname, c):
    w, h = LAYOUT['slotW'], 10
    img = canvas(w, h)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle(R(0, 0, w, 10), 4 * T, fill=shade(c['top'], -30) + (255,))
    d.rounded_rectangle(R(2, 2, w - 2, 8), 3 * T, fill=(22, 21, 20, 255))
    d.line(R(4, 8.6, w - 4, 8.6), fill=shade(c['top'], 22) + (255,), width=T)
    save('%s_slot' % cname, grain(img, cname + 'slot', 1.5), w, h)


def display(cname, c):
    w, h = 184, 34
    img = canvas(w, h)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle(R(0, 0, w, h), 4 * T, fill=shade(c['face'], -44) + (255,))
    d.line(R(4, h - 0.6, w - 4, h - 0.6), fill=shade(c['face'], 20) + (255,), width=T)
    d.rounded_rectangle(R(3, 3, w - 3, h - 3), 3 * T, fill=(12, 20, 14, 255))
    glass = vgrad(round((w - 8) * T), round(8 * T), (40, 56, 44), (12, 20, 14))
    img.paste(glass, (round(4 * T), round(4 * T)))
    save('%s_display' % cname, grain(img, cname + 'display', 1.0), w, h)


def cart():
    w, h = 160, 90
    img = canvas(w, h)
    img.alpha_composite(soft_shadow(img.size, R(2, 2, w - 2, h), 6 * T, (2 * T, 2 * T), 80, 1.5))
    d = ImageDraw.Draw(img)
    shell = (112, 114, 118)
    d.rounded_rectangle(R(2, 0, w - 4, h), 6 * T, fill=shell + (255,))
    d.rectangle(R(2, 70, w - 4, h), fill=shell + (255,))
    d.line(R(4, 0.6, w - 6, 0.6), fill=(150, 152, 156, 255), width=T)
    for i in range(6):
        y = 4 + i * 2.8
        d.line(R(12, y, w - 14, y), fill=(88, 90, 94, 255), width=T)
        d.line(R(12, y + 1, w - 14, y + 1), fill=(132, 134, 138, 255), width=T)
    d.rounded_rectangle(R(9, 21, w - 11, 59), 2 * T, fill=(84, 86, 90, 255))           # recess
    d.rectangle(R(11, 23, w - 13, 57), fill=(28, 26, 64, 255))                           # label
    d.rectangle(R(13, 25, w - 15, 28), fill=(196, 58, 48, 255))
    d.rectangle(R(13, 53, w - 15, 54.5), fill=(196, 58, 48, 255))
    d.line(R(4, 64, w - 6, 64), fill=(92, 94, 98, 255), width=T)
    save('cart', grain(img, 'cart', 2.5), w, h)


def plug(name, colour):
    w, h = 18, 34
    img = canvas(w, h)
    d = ImageDraw.Draw(img)
    d.line(R(9, 12, 9, 16, 12, 21, 14.5, 27, 15, 34), fill=(26, 26, 28, 255), width=round(2.6 * T), joint='curve')
    d.rounded_rectangle(R(1, 0, 17, 12), 3 * T, fill=colour + (255,))
    d.rounded_rectangle(R(1, 0, 17, 4), 2 * T, fill=shade(colour, 28) + (255,))
    d.rounded_rectangle(R(6, 11, 12, 15), 1.5 * T, fill=shade(colour, -30) + (255,))
    save(name, grain(img, name, 2), w, h)


def knob(name, angle_deg):
    import math
    w = h = 24
    img = canvas(w, h)
    d = ImageDraw.Draw(img)
    d.ellipse(R(0.5, 1.5, 23.5, 23.5), fill=(0, 0, 0, 90))
    d.ellipse(R(0.5, 0.5, 22.5, 22.5), fill=(46, 44, 40, 255))
    for i in range(24):
        a = math.radians(i * 15)
        x0, y0 = 11.5 + math.cos(a) * 9.5, 11.5 + math.sin(a) * 9.5
        x1, y1 = 11.5 + math.cos(a) * 11, 11.5 + math.sin(a) * 11
        d.line(R(x0, y0, x1, y1), fill=(84, 80, 72, 255), width=T)
    d.ellipse(R(3.5, 3.5, 19.5, 19.5), fill=(66, 63, 58, 255))
    d.ellipse(R(5, 4.5, 16, 14), fill=(78, 75, 69, 255))
    a = math.radians(angle_deg)
    d.line(R(11.5, 11.5, 11.5 + math.cos(a) * 7.5, 11.5 - math.sin(a) * 7.5), fill=(236, 230, 214, 255), width=round(1.8 * T))
    save(name, grain(img, name, 1.5), w, h)


def lua():
    L = LAYOUT
    lines = ['-- Generated by tools/build_console_art.py: sizes of the console art and its layout numbers.',
             'local _, FA = ...', 'FA.CONSOLE_ART = {',
             '  dir = "Interface\\\\AddOns\\\\ForeverArcade\\\\Media\\\\Console\\\\",',
             '  texel = %d,' % T]
    for k in sorted(L): lines.append('  %s = %s,' % (k, L[k]))
    lines.append('  parts = {')
    for n in sorted(PARTS):
        w, h, tw, th = PARTS[n]
        lines.append('    %s = { w = %s, h = %s, tw = %d, th = %d },' % (n, w, h, tw, th))
    lines.append('  },')
    lines.append('  files = { %s },' % ', '.join('"%s"' % f for f in sorted(FILES)))
    lines.append('}')
    path = os.path.join(ROOT, 'UI', 'ConsoleArt.lua')
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', newline='\n') as f: f.write('\n'.join(lines) + '\n')


for cname, c in COLOURS.items():
    deck(cname, c)
    button(cname, c, False); button(cname, c, True)
    turbo(cname, c, False); turbo(cname, c, True)
    port(cname, c); slot(cname, c); display(cname, c)
cart()
plug('plug_pad', (36, 36, 40))
plug('plug_gun', (214, 108, 34))
knob('knob_on', 50)
knob('knob_off', 220)
lua()
print('wrote', len(FILES), 'textures to', OUT)
