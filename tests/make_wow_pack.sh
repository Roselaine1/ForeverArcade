#!/bin/sh
# Builds the game packs tests/test_wow.py plays, from the public test ROMs cloned next to the repo
# (christopherpow/nes-test-roms -> ../nes-test-roms, PeterLemon/SNES -> ../snes-tests), then:
#   python3 tests/test_wow.py /tmp/fa_addons
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
N="$HERE/../../nes-test-roms"; S="$HERE/../../snes-tests"
OUT=${1:-/tmp/fa_addons}
rm -f /tmp/fa_wow_games.zip
node "$HERE/convert_node.js" /tmp/fa_wow_games.zip \
  "$N/other/high-hopes.nes" "$N/spritecans-2011/spritecans.nes" "$N/scrolltest/scroll.nes" \
  "$N/other/quantum_disco_brothers_by_wAMMA.nes" \
  "$S/PPU/Mode7/StarWars/StarWars.sfc" "$S/PPU/HDMA/WaveHDMA/WaveHDMA.sfc" \
  "$S/PPU/Blend/HiColor/HiColor575Myst/HiColor575Myst.sfc"
mkdir -p "$OUT"
(cd "$OUT" && unzip -q -o /tmp/fa_wow_games.zip)
echo "packs in $OUT"
