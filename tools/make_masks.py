# Builds Media/masks.tga: 256 one-row 8-pixel masks (white, alpha = bit set), each row
# repeated 4 times so nearest-filter sampling never bleeds into a neighbouring mask.
import struct, sys
W, H = 8, 1024
px = bytearray()
for y in range(H):
    m = y // 4
    for k in range(W):
        on = (m >> (7 - k)) & 1
        px += bytes([255, 255, 255, 255 if on else 0])  # BGRA
hdr = struct.pack('<BBBHHBHHHHBB', 0, 0, 2, 0, 0, 0, 0, 0, W, H, 32, 0x28)  # top-left origin, 8 alpha bits
open(sys.argv[1], 'wb').write(hdr + px)
print('wrote', sys.argv[1], len(hdr + px), 'bytes')
