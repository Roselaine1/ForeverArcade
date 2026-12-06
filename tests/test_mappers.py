# Unit tests for every mapper: synthetic cartridges where each 8 KB PRG bank starts with its own
# bank number and each 1 KB CHR bank starts with its number (2 bytes). Register writes follow the
# NESdev documentation; checks assert which banks / nametables / IRQs result.
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
from luaenv import new_env
L, FA = new_env()
L.globals().FA = FA
make = L.eval('''function(FA, mapper, prgK, chrK, mirrorV)
  local b = {}
  local n = 0
  local function put(v) b[n] = v; n = n + 1 end
  put(78); put(69); put(83); put(26); put(prgK / 16); put(chrK / 8)
  put((mapper % 16) * 16 + (mirrorV and 1 or 0) + 2); put(mapper - mapper % 16)
  for _ = 8, 15 do put(0) end
  local prgBytes = prgK * 1024
  for i = 0, prgBytes - 1 do
    local v = 0
    if i % 8192 == 0 then v = (i / 8192) % 256 end
    if i == prgBytes - 16 then v = 0x4C elseif i == prgBytes - 15 then v = 0xF0 elseif i == prgBytes - 14 then v = 0xFF end
    if i >= prgBytes - 6 then v = (i % 2 == 0) and 0xF0 or 0xFF end
    put(v)
  end
  for i = 0, chrK * 1024 - 1 do
    local v = 0
    if i % 1024 == 0 then v = (i / 1024) % 256 elseif i % 1024 == 1 then v = math.floor(i / 1024 / 256) end
    put(v)
  end
  local nes, err = FA.NewNES(b, n)
  if not nes then error(err) end
  return nes
end''')
chrid = L.eval('''function(nes, which, slot)
  local m = nes.mapper
  local t = (which == "bg" and (m.bgOff or m.chrOff)) or (which == "sp" and (m.spOff or m.chrOff)) or m.chrOff
  local o = t[slot]
  return m.chr[o] + 256 * m.chr[o + 1], o
end''')
ntid = L.eval('''function(nes, s)
  local p = nes.ppu
  if p.ntT[s] == p.ciram[0] then return "A" elseif p.ntT[s] == p.ciram[1] then return "B" end
  if p.ntT[s] == nes.mapper.chr then return "C" .. (p.ntO[s] / 1024) end
  return "X"
end''')
fails, count = [], 0
def run(name, mapper, steps, prgK=512, chrK=256, mirrorV=True):
    global count
    nes = make(FA, mapper, prgK, chrK, mirrorV)
    m = nes.mapper
    for i, st in enumerate(steps):
        kind = st[0]
        try:
            if kind == 'w': nes.write(st[1], st[2])
            elif kind == 'latch': m.latch(st[1])
            elif kind == 'ctrl': nes.write(0x2000, st[1])
            elif kind == 'clock': m.cpuClock(st[1])
            elif kind == 'scan': m.scanline(st[1])
            elif kind == 'frame': nes.frame(True)
            elif kind == 'prg':
                got = [nes.read(a) for a in (0x8000, 0xA000, 0xC000, 0xE000)]
                exp = [g if e is None else e for g, e in zip(got, st[1])]
                assert got == exp, 'PRG %s != %s' % (got, exp)
            elif kind in ('chr', 'bg', 'sp'):
                for slot, e in st[1].items():
                    g = chrid(nes, kind, slot)[0]
                    assert g == e, '%s slot %d = %d, want %d' % (kind, slot, g, e)
            elif kind == 'chroff':
                for slot, e in st[1].items():
                    g = chrid(nes, 'io', slot)[1]
                    assert g == e, 'chr offset slot %d = %d, want %d' % (slot, g, e)
            elif kind == 'nt':
                got = ''.join(ntid(nes, s)[0] if ntid(nes, s)[0] in 'ABX' else '%' for s in range(4))
                full = [ntid(nes, s) for s in range(4)]
                exp = st[1]
                if isinstance(exp, list): assert full == exp, 'NT %s != %s' % (full, exp)
                else: assert got == exp, 'NT %s != %s' % (got, exp)
            elif kind == 'irq':
                g = bool(m.irq())
                assert g == st[1], 'IRQ %s, want %s' % (g, st[1])
            elif kind == 'read':
                g = nes.read(st[1]); assert g == st[2], 'read %04X = %d, want %d' % (st[1], g, st[2])
            count += 1
        except AssertionError as e:
            fails.append('%s step %d: %s' % (name, i, e)); return
        except Exception as e:
            fails.append('%s step %d: ERROR %s' % (name, i, str(e).splitlines()[0])); return
L63 = 63  # last 8 KB bank of a 512 KB PRG
run('MMC2', 9, [('w', 0xA000, 5), ('w', 0xB000, 3), ('w', 0xC000, 4), ('w', 0xD000, 6), ('w', 0xE000, 7), ('w', 0xF000, 1),
    ('prg', [5, 13, 14, 15]), ('chr', {0: 16, 3: 19, 4: 28, 7: 31}), ('nt', 'AABB'),
    ('latch', 0x0FD8), ('chr', {0: 12, 4: 28}), ('latch', 0x1FDB), ('chr', {4: 24, 7: 27}),
    ('latch', 0x0FE8), ('chr', {0: 16}), ('frame',)], prgK=128, chrK=128)
run('MMC4', 10, [('w', 0xA000, 3), ('prg', [6, 7, 62, 63]), ('w', 0xB000, 2), ('w', 0xC000, 5),
    ('chr', {0: 20}), ('latch', 0x0FDA), ('chr', {0: 8}), ('frame',)])
run('VRC4a/c (21)', 21, [('w', 0x8000, 4), ('w', 0xA000, 5), ('w', 0x9004, 2), ('prg', [62, 5, 4, 63]),
    ('w', 0xB000, 3), ('w', 0xB002, 1), ('w', 0xB004, 5), ('w', 0xB006, 0),
    ('w', 0xC000, 7), ('w', 0xC040, 0), ('w', 0xC080, 9), ('chr', {0: 19, 1: 5, 2: 7, 3: 9}),
    ('w', 0x9000, 1), ('nt', 'AABB'), ('w', 0x9000, 3), ('nt', 'BBBB'),
    ('w', 0xF000, 0), ('w', 0xF002, 0xF), ('w', 0xF004, 0x06), ('clock', 15), ('irq', False), ('clock', 1), ('irq', True),
    ('w', 0xF006, 0), ('irq', False),
    ('w', 0xF000, 0xE), ('w', 0xF002, 0xF), ('w', 0xF004, 0x02), ('clock', 114), ('irq', False), ('clock', 113), ('irq', False),
    ('clock', 1), ('irq', True), ('frame',)])
run('VRC2a (22)', 22, [('w', 0xB000, 6), ('chr', {0: 3}), ('w', 0xB002, 1), ('chr', {0: 11}), ('w', 0x9000, 1), ('nt', 'AABB')])
run('VRC2b/4e (23)', 23, [('w', 0x8000, 3), ('w', 0xB000, 2), ('w', 0xB002, 8), ('w', 0xC004, 1), ('w', 0xC000, 3),
    ('prg', [3, None, 62, 63]), ('chr', {0: 2, 1: 8, 2: 19}), ('w', 0x9000, 1), ('nt', 'AABB')])
run('VRC2c/4b/4d (25)', 25, [('w', 0xB000, 4), ('w', 0xB002, 1), ('w', 0xB001, 9), ('w', 0xC008, 2), ('w', 0xC000, 1),
    ('chr', {0: 20, 1: 9, 2: 33})])
run('VRC6 (24)', 24, [('w', 0x8000, 2), ('w', 0xC000, 9), ('prg', [4, 5, 9, 63]),
    ('w', 0xD000, 10), ('w', 0xD001, 11), ('w', 0xD002, 12), ('w', 0xD003, 13),
    ('w', 0xE000, 14), ('w', 0xE001, 15), ('w', 0xE002, 16), ('w', 0xE003, 17),
    ('w', 0xB003, 0x24), ('chr', {0: 10, 3: 13, 4: 14, 7: 17}), ('nt', 'AABB'),
    ('w', 0xF000, 0xFF), ('w', 0xF001, 0x06), ('clock', 1), ('irq', True), ('w', 0xF002, 0), ('irq', False), ('frame',)])
run('VRC6 (26)', 26, [('w', 0xD001, 40), ('w', 0xD002, 41), ('chr', {1: 41, 2: 40})])
run('VRC7', 85, [('w', 0x8000, 3), ('w', 0x8010, 4), ('w', 0x9000, 5), ('w', 0xA000, 6), ('w', 0xA010, 7),
    ('w', 0xD008, 9), ('w', 0xE000, 1), ('prg', [3, 4, 5, 63]), ('chr', {0: 6, 1: 7, 7: 9}), ('nt', 'AABB'),
    ('w', 0xE010, 0xFE), ('w', 0xF000, 0x06), ('clock', 1), ('irq', False), ('clock', 1), ('irq', True), ('w', 0xF010, 0), ('irq', False)])
run('VRC3', 73, [('w', 0xF000, 2), ('prg', [4, 5, 62, 63]), ('w', 0x8000, 0), ('w', 0x9000, 0xF), ('w', 0xA000, 0xF), ('w', 0xB000, 0xF),
    ('w', 0xC000, 0x02), ('clock', 15), ('irq', False), ('clock', 1), ('irq', True), ('w', 0xD000, 0), ('irq', False)], chrK=0)
run('VRC1', 75, [('w', 0x8000, 1), ('w', 0xA000, 2), ('w', 0xC000, 3), ('w', 0x9000, 7), ('w', 0xE000, 2), ('w', 0xF000, 3),
    ('prg', [1, 2, 3, 63]), ('chr', {0: 72, 3: 75, 4: 76, 7: 79}), ('nt', 'AABB')])
run('Namco 163', 19, [('w', 0xE000, 3), ('w', 0xE800, 4), ('w', 0xF000, 5), ('prg', [3, 4, 5, 63])] +
    [('w', 0x8000 + i * 0x800, 20 + i) for i in range(8)] +
    [('chr', {0: 20, 7: 27}), ('w', 0xC000, 0xE0), ('w', 0xC800, 0xE1), ('w', 0xD000, 0xE0), ('w', 0xD800, 0xE1), ('nt', 'ABAB'),
     ('w', 0xD800, 10), ('nt', ['A', 'B', 'A', 'C10']),
     ('w', 0x5000, 0xFE), ('w', 0x5800, 0xFF), ('read', 0x5000, 0xFE), ('clock', 1), ('irq', True), ('w', 0x5000, 0), ('irq', False), ('frame',)])
run('FME-7', 69, [('w', 0x8000, 9), ('w', 0xA000, 4), ('w', 0x8000, 0xA), ('w', 0xA000, 5), ('w', 0x8000, 0xB), ('w', 0xA000, 6),
    ('prg', [4, 5, 6, 63]), ('w', 0x8000, 0), ('w', 0xA000, 33), ('chr', {0: 33}), ('w', 0x8000, 0xC), ('w', 0xA000, 1), ('nt', 'AABB'),
    ('w', 0x8000, 8), ('w', 0xA000, 7), ('read', 0x6000, 7), ('w', 0x8000, 8), ('w', 0xA000, 0xC0), ('w', 0x6001, 0x5A), ('read', 0x6001, 0x5A),
    ('w', 0x8000, 0xE), ('w', 0xA000, 0x10), ('w', 0x8000, 0xF), ('w', 0xA000, 0), ('w', 0x8000, 0xD), ('w', 0xA000, 0x81),
    ('clock', 16), ('irq', False), ('clock', 1), ('irq', True), ('w', 0x8000, 0xD), ('w', 0xA000, 0x81), ('irq', False), ('frame',)])
run('Sunsoft-3', 67, [('w', 0xF800, 3), ('prg', [6, 7, 62, 63]), ('w', 0x8800, 5), ('chr', {0: 10, 1: 11}), ('w', 0xE800, 1), ('nt', 'AABB'),
    ('w', 0xC800, 0), ('w', 0xC800, 0x10), ('w', 0xD800, 0x10), ('clock', 16), ('irq', False), ('clock', 1), ('irq', True)])
run('Sunsoft-4', 68, [('w', 0xC000, 5), ('w', 0xD000, 6), ('w', 0xE000, 0x10), ('nt', ['C133', 'C134', 'C133', 'C134']),
    ('w', 0xE000, 0x11), ('nt', ['C133', 'C133', 'C134', 'C134']), ('w', 0xE000, 0x00), ('nt', 'ABAB'),
    ('w', 0xF000, 2), ('prg', [4, 5, 62, 63]), ('w', 0xB000, 9), ('chr', {6: 18, 7: 19}), ('frame',)])
run('Sunsoft-2 (89)', 89, [('w', 0x8000, 0xBD), ('prg', [6, 7, 62, 63]), ('chr', {0: 104, 7: 111}), ('nt', 'BBBB')])
run('Sunsoft-1', 184, [('w', 0x6000, 0x35), ('chr', {0: 20, 3: 23, 4: 28, 7: 31})], prgK=32)
run('Bandai FCG', 16, [('w', 0x8008, 3), ('prg', [6, 7, 62, 63]), ('w', 0x8000, 12), ('w', 0x6001, 9), ('chr', {0: 12, 1: 9}),
    ('w', 0x8009, 1), ('nt', 'AABB'), ('w', 0x800B, 0x10), ('w', 0x800C, 0), ('w', 0x800A, 1), ('clock', 15), ('irq', False),
    ('clock', 1), ('irq', True), ('w', 0x800A, 0), ('irq', False)])
run('Jaleco SS88006', 18, [('w', 0x8000, 5), ('w', 0x8001, 1), ('w', 0x8002, 3), ('w', 0x9000, 7), ('prg', [21, 3, 7, 63]),
    ('w', 0xA000, 4), ('w', 0xA001, 1), ('w', 0xD003, 2), ('chr', {0: 20, 7: 32}), ('w', 0xF002, 1), ('nt', 'ABAB'),
    ('w', 0xE000, 0), ('w', 0xE001, 1), ('w', 0xF000, 0), ('w', 0xF001, 1), ('clock', 16), ('irq', False), ('clock', 1), ('irq', True),
    ('w', 0xF000, 0), ('irq', False), ('w', 0xF001, 0x09), ('clock', 1), ('irq', True)])
run('Irem G-101', 32, [('w', 0x8000, 3), ('w', 0xA000, 4), ('w', 0x9000, 2), ('prg', [62, 4, 3, 63]), ('w', 0xB003, 9), ('chr', {3: 9}), ('nt', 'ABAB')])
run('Irem H3001', 65, [('w', 0x8000, 3), ('w', 0xA000, 4), ('w', 0xC000, 5), ('prg', [3, 4, 5, 63]), ('w', 0xB007, 12), ('chr', {7: 12}),
    ('w', 0x9001, 0x80), ('nt', 'AABB'), ('w', 0x9005, 0), ('w', 0x9006, 0x10), ('w', 0x9004, 0), ('w', 0x9003, 0x80),
    ('clock', 15), ('irq', False), ('clock', 1), ('irq', True)])
run('Taito TC0190', 33, [('w', 0x8000, 0x45), ('w', 0x8001, 6), ('w', 0x8002, 3), ('w', 0x8003, 4)] +
    [('w', 0xA000 + i, 20 + i) for i in range(4)] + [('prg', [5, 6, 62, 63]), ('chr', {0: 6, 1: 7, 2: 8, 3: 9, 4: 20, 7: 23}), ('nt', 'AABB')])
run('Taito TC0690', 48, [('w', 0x8000, 5), ('w', 0xE000, 0x40), ('nt', 'AABB'), ('prg', [5, None, 62, 63]),
    ('w', 0xC000, 0xFD), ('w', 0xC001, 0), ('w', 0xC002, 0), ('scan', 0), ('irq', False), ('scan', 1), ('irq', False), ('scan', 2), ('irq', True),
    ('w', 0xC003, 0), ('irq', False)])
run('Taito X1-005', 80, [('w', 0x7EFA, 3), ('w', 0x7EFC, 4), ('w', 0x7EFE, 5), ('prg', [3, 4, 5, 63]), ('w', 0x7EF0, 6), ('w', 0x7EF2, 20),
    ('chr', {0: 6, 1: 7, 4: 20}), ('w', 0x7EF6, 1), ('nt', 'ABAB'), ('w', 0x7F05, 0x77), ('read', 0x7F85, 0x77)])
run('Taito X1-005 (207)', 207, [('w', 0x7EF0, 0x86), ('w', 0x7EF1, 0x02), ('nt', 'BBAA')])
run('Taito X1-017', 82, [('w', 0x7EFA, 12), ('prg', [3, None, None, 63]), ('w', 0x7EF0, 4), ('w', 0x7EF2, 30), ('chr', {0: 4, 4: 30}),
    ('w', 0x7EF6, 2), ('chr', {4: 4, 0: 30})])
run('Namco 108 (206)', 206, [('w', 0x8000, 6), ('w', 0x8001, 3), ('prg', [3, None, 62, 63]), ('w', 0x8000, 0), ('w', 0x8001, 10),
    ('w', 0x8000, 2), ('w', 0x8001, 30), ('chr', {0: 10, 1: 11, 4: 30})])
run('Namco 118 (88)', 88, [('w', 0x8000, 2), ('w', 0x8001, 5), ('w', 0x8000, 0), ('w', 0x8001, 4), ('chr', {0: 4, 1: 5, 4: 69})])
run('Namco 129 (154)', 154, [('w', 0x8000, 0x40), ('nt', 'BBBB'), ('w', 0x8000, 0x00), ('nt', 'AAAA')])
run('Namco 109 (76)', 76, [('w', 0x8000, 2), ('w', 0x8001, 3), ('chr', {0: 6, 1: 7})])
run('Namco 3425 (95)', 95, [('w', 0x8000, 0), ('w', 0x8001, 0x20), ('nt', 'BBAA')])
run('TxSROM (118)', 118, [('w', 0x8000, 0), ('w', 0x8001, 0x80), ('nt', 'BBAA')])
run('TQROM (119)', 119, [('w', 0x8000, 2), ('w', 0x8001, 0x41), ('chroff', {4: 64 * 1024 + 1024}), ('w', 0x2006, 0x10),
    ('w', 0x2006, 0x05), ('w', 0x2007, 0x99)], chrK=64)
run('MMC5', 5, [('w', 0x5100, 3), ('w', 0x5114, 0x81), ('w', 0x5115, 0x82), ('w', 0x5116, 0x83), ('w', 0x5117, 0x84), ('prg', [1, 2, 3, 4]),
    ('w', 0x5100, 1), ('w', 0x5115, 0x86), ('w', 0x5117, 0x8A), ('prg', [6, 7, 10, 11]),
    ('w', 0x5100, 0), ('w', 0x5117, 0x93), ('prg', [16, 17, 18, 19]), ('w', 0x5100, 2), ('w', 0x5115, 0x84), ('w', 0x5116, 0x89), ('w', 0x5117, 0xFF),
    ('prg', [4, 5, 9, 63]), ('w', 0x5101, 3)] + [('w', 0x5120 + i, 40 + i) for i in range(8)] +
    [('bg', {0: 40, 7: 47}), ('sp', {0: 40, 7: 47})] + [('w', 0x5128 + i, 60 + i) for i in range(4)] +
    [('bg', {0: 40}), ('ctrl', 0x20), ('bg', {0: 60, 3: 63, 4: 60, 7: 63}), ('sp', {0: 40, 7: 47}),
     ('w', 0x5101, 1), ('w', 0x5123, 5), ('w', 0x5127, 6), ('sp', {0: 20, 3: 23, 4: 24, 7: 27}),
     ('w', 0x5105, 0xE4), ('nt', 'ABXX'), ('w', 0x5205, 7), ('w', 0x5206, 9), ('read', 0x5205, 63), ('read', 0x5206, 0),
     ('w', 0x5203, 10), ('w', 0x5204, 0x80), ('scan', 0), ('scan', 9), ('irq', False), ('scan', 10), ('irq', True),
     ('read', 0x5204, 0xC0), ('irq', False), ('w', 0x5104, 2), ('w', 0x5C05, 0x55), ('read', 0x5C05, 0x55),
     ('w', 0x5102, 2), ('w', 0x5103, 1), ('w', 0x5113, 3), ('w', 0x6010, 0x42), ('read', 0x6010, 0x42), ('w', 0x5113, 0), ('read', 0x6010, 0),
     ('w', 0x5104, 1), ('w', 0x2001, 0x18), ('frame',)])
run('CPROM', 13, [('w', 0x8000, 2), ('chroff', {0: 0, 4: 8192, 7: 8192 + 3072})], prgK=32, chrK=0)
run('BNROM', 34, [('w', 0x8000, 3), ('prg', [12, 13, 14, 15])], prgK=128, chrK=0)
run('NINA-001', 34, [('w', 0x7FFD, 1), ('prg', [4, 5, 6, 7]), ('w', 0x7FFE, 5), ('chr', {0: 20, 3: 23})], prgK=64, chrK=64)
run('RAMBO-1', 64, [('w', 0x8000, 6), ('w', 0x8001, 3), ('w', 0x8000, 0x0F), ('w', 0x8001, 9), ('prg', [3, None, 9, 63]),
    ('w', 0x8000, 0x40), ('prg', [9, 3, None, 63]), ('w', 0x8000, 0x20), ('w', 0x8001, 21), ('w', 0x8000, 0x28), ('w', 0x8001, 22),
    ('chr', {0: 21, 1: 22})])
run('CNROM (185)', 185, [('w', 0x8000, 0), ('chroff', {0: 32 * 1024}), ('w', 0x8000, 0x11), ('chroff', {0: 0})], prgK=32, chrK=32)
run('GxROM', 66, [('w', 0x8000, 0x21), ('prg', [8, 9, 10, 11]), ('chr', {0: 8})], prgK=128, chrK=32)
run('Color Dreams', 11, [('w', 0x8000, 0x12), ('prg', [8, 9, 10, 11]), ('chr', {0: 8})], prgK=128, chrK=64)
run('Jaleco JF-11 (140)', 140, [('w', 0x6000, 0x23), ('prg', [8, 9, 10, 11]), ('chr', {0: 24})], prgK=128, chrK=128)
run('Mapper 87', 87, [('w', 0x6000, 0x01), ('chr', {0: 16}), ('w', 0x6000, 0x02), ('chr', {0: 8})], prgK=32, chrK=32)
run('Mapper 38', 38, [('w', 0x7000, 0x06), ('prg', [8, 9, 10, 11]), ('chr', {0: 8})], prgK=128, chrK=32)
run('Bandai 70', 70, [('w', 0x8000, 0x35), ('prg', [6, 7, 62, 63]), ('chr', {0: 40})])
run('Bandai 152', 152, [('w', 0x8000, 0xB5), ('nt', 'BBBB'), ('prg', [6, 7, 62, 63])])
run('Capcom 94', 94, [('w', 0x8000, 0x0C), ('prg', [6, 7, 62, 63])], chrK=0)
run('Mapper 180', 180, [('w', 0x8000, 3), ('prg', [0, 1, 6, 7])], prgK=128, chrK=0)
run('Irem 97', 97, [('w', 0x8000, 2), ('prg', [62, 63, 4, 5])], chrK=0)
run('Mapper 78', 78, [('w', 0x8000, 0x2B), ('prg', [6, 7, 62, 63]), ('chr', {0: 16}), ('nt', 'ABAB')])
run('Camerica Quattro', 232, [('w', 0x8000, 0x10), ('w', 0xC000, 1), ('prg', [18, 19, 22, 23])], chrK=0)
run('NINA-03 (79)', 79, [('w', 0x4100, 0x0B), ('prg', [4, 5, 6, 7]), ('chr', {0: 24})], prgK=64, chrK=64)
run('NINA-06 (113)', 113, [('w', 0x4100, 0xCA), ('prg', [4, 5, 6, 7]), ('chr', {0: 80}), ('nt', 'ABAB')], prgK=128, chrK=128)
run('AxROM', 7, [('w', 0x8000, 0x12), ('prg', [8, 9, 10, 11]), ('nt', 'BBBB')], prgK=256, chrK=0)
run('Camerica 71', 71, [('w', 0xC000, 3), ('prg', [6, 7, 14, 15])], prgK=128, chrK=0)
# every registered mapper must have been tested
tested = {9, 10, 21, 22, 23, 25, 24, 26, 85, 73, 75, 19, 69, 67, 68, 89, 184, 16, 18, 32, 65, 33, 48, 80, 207, 82, 206, 88, 154, 76, 95,
          118, 119, 5, 13, 34, 64, 185, 66, 11, 140, 87, 38, 70, 152, 94, 180, 97, 78, 232, 79, 113, 7, 71}
registered = set(int(k) for k in FA.MapperSetup.keys())
untested = sorted(registered - tested - {0, 1, 2, 3, 4, 159, 210, 93})
print('mappers registered:', len(registered), ' checks passed:', count)
if untested: print('NOT unit-tested here:', untested)
if fails:
    print('FAILURES:'); [print('  ' + f) for f in fails]; sys.exit(1)
print('ALL MAPPER UNIT TESTS PASSED')
