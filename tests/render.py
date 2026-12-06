# Renders ROMs in the Lua emulator to PNGs (for chips the reference emulator can't run).
import sys, os, numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(__file__))
from compare import lua_nes
from luaenv import new_env
_, FA = new_env(['Core/Bits.lua', 'Core/CPU.lua', 'Core/PPU.lua', 'Core/Mappers.lua', 'Core/NES.lua'])
PAL = [0x747474,0x24188C,0x0000A8,0x44009C,0x8C0074,0xA80010,0xA40000,0x7C0800,0x402C00,0x004400,0x005000,0x003C14,0x183C5C,0,0,0,
       0xBCBCBC,0x0070EC,0x2038EC,0x8000F0,0xBC00BC,0xE40058,0xD82800,0xC84C0C,0x887000,0x009400,0x00A800,0x009038,0x008088,0,0,0,
       0xFCFCFC,0x3CBCFC,0x5C94FC,0xCC88FC,0xF478FC,0xFC74B4,0xFC7460,0xFC9838,0xF0BC3C,0x80D010,0x4CDC48,0x58F898,0x00E8D8,0x787878,0,0,
       0xFCFCFC,0xA8E4FC,0xC4D4FC,0xD4C8FC,0xFCC4FC,0xFCC4D8,0xFCBCB0,0xFCD8A8,0xFCE4A0,0xE0FCA0,0xA8F0BC,0xB0FCCC,0x9CFCF0,0xC4C4C4,0,0]
RGB = np.array([[(c >> 16) & 255, (c >> 8) & 255, c & 255] for c in PAL], np.uint8)
def render(path, frames, presses=None):
    L, nes, dump = lua_nes(path)
    for f in range(frames):
        if presses and f in presses: nes.setButtons(presses[f])
        nes.frame(True)
    idx = np.frombuffer(dump(nes).encode('latin-1'), np.uint8).reshape(240, 256)
    return RGB[idx]
if __name__ == '__main__':
    out, items = sys.argv[1], sys.argv[2:]
    imgs = []
    for it in items:
        p, n = it.rsplit(':', 1)
        imgs.append(render(p, int(n))); print('rendered', os.path.basename(p))
    W = Image.new('RGB', (256 * len(imgs), 240))
    for i, a in enumerate(imgs): W.paste(Image.fromarray(a), (256 * i, 0))
    W.save(out)
