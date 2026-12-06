import sys, os, glob
sys.path.insert(0, os.path.dirname(__file__))
from compare import compare
R = os.environ.get('NES_TEST_ROMS', os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'nes-test-roms')) + '/'
roms = [
 ('other/nestest.nes', 60), ('scrolltest/scroll.nes', 200), ('spritecans-2011/spritecans.nes', 200),
 ('full_palette/full_palette.nes', 60), ('ny2011/ny2011.nes', 300), ('other/high-hopes.nes', 300),
 ('sprite_hit_tests_2005.10.05/01.basics.nes', 120), ('sprite_hit_tests_2005.10.05/02.alignment.nes', 120),
 ('sprite_hit_tests_2005.10.05/05.left_clip.nes', 120), ('sprite_hit_tests_2005.10.05/09.timing_order.nes', 120),
 ('240pee/240pee.nes', 200), ('other/PCM.demo.wgraphics.nes', 200),
 ('other/quantum_disco_brothers_by_wAMMA.nes', 300), ('other/oam3.nes', 120),
 ('other/test001.nes', 120), ('mmc3_test_2/rom_singles/1-clocking.nes', 200),
 ('blargg_ppu_tests_2005.09.15b/palette_ram.nes', 60), ('blargg_ppu_tests_2005.09.15b/vram_access.nes', 60),
 ('other/snow.nes', 200), ('other/Streemerz_bundle.nes', 120),
]
bad = []
for p, n in roms:
    fp = R + p
    if not os.path.exists(fp): print('missing', p); continue
    try:
        m = compare(fp, n)[0]
        if m < 0.999: bad.append((p, m))
    except Exception as e:
        print('%-45s ERROR %s' % (p, str(e).splitlines()[0][:120])); bad.append((p, 'err'))
print('below 99.9%:', bad)
