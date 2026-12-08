# Screenshot of the "Your games" cover shelf, for checking by eye. Games are public test ROMs and
# homebrew; covers are simple pictures this script draws (no real box art). usage: shots_shelf.py <out.png>
import os, sys, subprocess, tempfile, zipfile
from PIL import Image, ImageDraw, ImageFont
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import fa_env, wowshot
TR = os.path.abspath(os.path.join(HERE, '..', '..', 'nes-test-roms'))
SN = os.path.abspath(os.path.join(HERE, '..', '..', 'snes-tests'))
out = sys.argv[1] if len(sys.argv) > 1 else '/tmp/shelf.png'
work = tempfile.mkdtemp(prefix='fa_shelf_')


def cover(title, c1, c2):
    im = Image.new('RGB', (192, 256))
    d = ImageDraw.Draw(im)
    for y in range(256):
        k = y / 255
        d.line([(0, y), (191, y)], fill=tuple(int(c1[i] * (1 - k) + c2[i] * k) for i in range(3)))
    d.ellipse([46, 90, 146, 190], outline=(255, 255, 255), width=6)
    f = ImageFont.truetype(wowshot.FONT, 22)
    d.text((96, 40), title, font=f, fill=(255, 255, 255), anchor='mm')
    tga = Image.new('RGB', (256, 256), (16, 16, 20)); tga.paste(im, (0, 0))
    raw = bytes([0, 0, 2] + [0] * 9 + [0, 1, 0, 1, 24, 0x20]) + tga.tobytes('raw', 'BGR')
    p = os.path.join(work, title + '.tga'); open(p, 'wb').write(raw); return p


games = [
    (TR + '/nes15-1.0.0/nes15-NTSC.nes', 'NES 15', cover('NES 15', (40, 90, 200), (10, 20, 60))),
    (TR + '/other/high-hopes.nes', 'High Hopes', cover('HOPES', (200, 80, 40), (60, 10, 20))),
    (TR + '/spritecans-2011/spritecans.nes', 'Sprite Cans', None),
    (TR + '/other/quantum_disco_brothers_by_wAMMA.nes', 'Quantum Disco Brothers', cover('DISCO', (150, 40, 180), (20, 10, 50))),
    (TR + '/scrolltest/scroll.nes', 'The Scroll Test', None),
    (SN + '/PPU/Mode7/StarWars/StarWars.sfc', 'Star Wars Mode 7 Demo', cover('MODE 7', (30, 160, 120), (5, 30, 30))),
    (SN + '/PPU/HDMA/WaveHDMA/WaveHDMA.sfc', 'Wave HDMA', None),
    (SN + '/PPU/Mode7/Perspective/Perspective.sfc', 'Perspective', cover('3D', (220, 180, 40), (60, 30, 5))),
]
args = [g[0] + '::' + g[1] + ('::' + g[2] if g[2] else '') for g in games]
subprocess.run(['node', os.path.join(HERE, 'convert_node.js'), work + '/g.zip'] + args, check=True, capture_output=True)
data = os.path.join(work, 'AddOns')
zipfile.ZipFile(work + '/g.zip').extractall(data)
wowshot.DATA = data
L, G, FA, titles = fa_env.load(1920, 1080, 1.0, data)
frame = G.ForeverArcadeFrame
G.ForeverArcadeDB.effects = False
frame.Show(frame)
fa_env.tick(G, 0.5, 0.02)
im = wowshot.render(L)
l, b, w, h = G.MOCK.rect(frame.monitor.casing if frame.monitor.casing else frame)
im.save(out)
print('saved', out, im.size)
