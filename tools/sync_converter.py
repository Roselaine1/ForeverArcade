# Copies the mapper list from Core/Mappers.lua (FA.MapperNames) into the converter's FA_SUPPORTED.
import sys, os, re, json
sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'tests'))
from luaenv import new_env
_, FA = new_env(['Core/Bits.lua', 'Core/Mappers.lua'])
names = {int(k): v for k, v in FA.MapperNames.items()}
js = 'const FA_SUPPORTED = ' + json.dumps({str(k): names[k] for k in sorted(names)}, ensure_ascii=False) + ';'
p = os.path.join(os.path.dirname(__file__), '..', 'ForeverArcade ROM Converter.html')
s = open(p, encoding='utf-8').read()
s2 = re.sub(r'const FA_SUPPORTED = \{.*?\};', lambda m: js, s, count=1, flags=re.S)
assert s2 != s or js in s
open(p, 'w', encoding='utf-8').write(s2)
print(len(names), 'mappers synced')
# SNES coprocessor chips the emulator rejects (FA.SnesUnsupportedChips in Snes/SNES.lua)
_, FA2 = new_env(['Core/Bits.lua', 'Core/PPU.lua', 'Snes/SNES.lua'])
chips = {int(k): v for k, v in FA2.SnesUnsupportedChips.items()}
js2 = 'const FA_SNES_CHIPS = ' + json.dumps({str(k): chips[k] for k in sorted(chips)}) + ';'
s = open(p, encoding='utf-8').read()
s3 = re.sub(r'const FA_SNES_CHIPS = \{.*?\};', lambda m: js2, s, count=1, flags=re.S)
open(p, 'w', encoding='utf-8').write(s3)
print(len(chips), 'SNES chip names synced')
# inline converter/*.js between their markers
s = open(p, encoding='utf-8').read()
for tag, src in (('VORBIS', 'vorbis.js'), ('SNES SOUND', 'snessound.js')):
    code = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'converter', src), encoding='utf-8').read().rstrip('\n')
    s = re.sub(r'(// BEGIN ' + tag + r' \(generated[^\n]*\n).*?(// END ' + tag + ')', lambda m: m.group(1) + code + '\n' + m.group(2), s, count=1, flags=re.S)
open(p, 'w', encoding='utf-8').write(s)
print('converter scripts inlined')
