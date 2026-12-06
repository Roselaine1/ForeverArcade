# Writes the sound CPU's state as a standard .spc file (for reference players such as libgme),
# taken just after the game has uploaded its sound program and started it.
# usage: python3 snestools/spc_dump.py game.sfc out.spc [extra frames after start]
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from run_rom import machine
path, out = sys.argv[1], sys.argv[2]
extra = int(sys.argv[3]) if len(sys.argv) > 3 else 0
L, FA, snes = machine(path)
f = 0
while snes.apu.hle is not None and f < 600:
    snes.frame(False); f += 1
for i in range(extra): snes.frame(False); f += 1
st = snes.spc.getState()
A, X, Y, SP, PC, PSW = [int(st[i]) for i in range(1, 7)]
ram = bytearray(int(snes.aram[i]) for i in range(65536))
for i in range(4): ram[0xF4 + i] = int(snes.apu.toSpc[i])
dsp = bytes(int(snes.dsp[i]) for i in range(128))
h = bytearray(0x100)
h[0:33] = b'SNES-SPC700 Sound File Data v0.30'
h[0x21:0x25] = bytes([26, 26, 27, 30])
h[0x25:0x2C] = bytes([PC & 255, PC >> 8, A, X, Y, PSW, SP & 255])
open(out, 'wb').write(bytes(h) + bytes(ram) + dsp + bytes(64) + bytes(64))
print('spc state after frame %d: PC=%04x, written %s' % (f, PC, out))
