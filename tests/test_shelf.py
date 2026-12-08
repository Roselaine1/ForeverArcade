# The cover shelf ("Your games"): only visible tiles exist, scrolling, search, the A-Z strip, covers and
# the cartridge stand-in, picking, Escape in the search box, and the old-folders notice. Made-up titles only.
# Run: python3 tests/test_shelf.py
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import fa_env

L, G, FA, _ = fa_env.load()
parent = G.CreateFrame('Frame', None, G.UIParent)
parent.SetSize(parent, 600, 560); parent.SetPoint(parent, 'CENTER')
picked = []
shelf = FA.NewShelf(parent, lambda g: picked.append(g.title))

words = ['Alpha', 'Bravo', 'Comet', 'Delta', 'Ember', 'Fable', 'Gale', 'Harbor', 'Iris', 'Jolt', 'Kite', 'Lumen',
         'Meadow', 'Nova', 'Orbit', 'Pixel', 'Rover', 'Saber', 'Tundra', 'Umber', 'Vale', 'Willow', 'Yonder', 'Zephyr']
titles = ['%s %d' % (w, i) for w in words for i in range(1, 5)]                  # 96, no Q or X
titles += ['Metal Dog', 'Metaphor', 'Big Meta', 'The Moss', '1942', 'Saber Two'] + ['Comet %d' % i for i in range(5, 23)]
titles = titles[:120]
key = lambda t: t.lower()[4:] if t.lower().startswith('the ') else t.lower()
titles.sort(key=key)
games = []
for i, t in enumerate(titles):
    k = key(t)
    games.append({'title': t, 'id': '%08x' % i, 'system': 'SNES' if i % 7 == 0 else 'NES', 'addon': 'X',
                  'sortKey': k, 'letter': k[0].upper() if k[0].isalpha() else '#',
                  'cover': ('Interface\\AddOns\\X\\Covers\\%08x' % i) if i % 2 == 0 else None})
lua_games = L.table_from([L.table_from({k: v for k, v in g.items() if v is not None}) for g in games])
shelf.setGames(lua_games, L.table_from(['ForeverArcade_OldOne', 'ForeverArcade_OldTwo']))

print('games', shelf.count(), 'tiles made', shelf.tileCount(), 'shown', shelf.visibleTiles())
assert shelf.count() == 120
assert 4 <= shelf.tileCount() <= 16, shelf.tileCount()
assert shelf.visibleTiles() == shelf.tileCount()

def tile_titles():
    return [t.title._text for t in shelf.tiles.values() if t._shown]
assert tile_titles()[0] == titles[0], (tile_titles(), titles[:4])

# mouse wheel: one row (4 games) per notch
shelf.grid._scripts.OnMouseWheel(shelf.grid, -1)
assert shelf.first() == 5, shelf.first()
assert tile_titles()[0] == titles[4]
shelf.grid._scripts.OnMouseWheel(shelf.grid, 1)
shelf.grid._scripts.OnMouseWheel(shelf.grid, 1)            # can't go above the top
assert shelf.first() == 1

# search filters as you type, case-insensitive, anywhere in the title
s = shelf.search
s.SetText(s, 'meta'); s._scripts.OnTextChanged(s, True)
assert shelf.count() == 3 and sorted(tile_titles()) == ['Big Meta', 'Metal Dog', 'Metaphor'], tile_titles()
# Escape clears the search and keeps the shelf open
s._scripts.OnEscapePressed(s)
assert s.GetText(s) == '' and shelf.count() == 120 and parent._shown

# A-Z strip: jump to the first M game; letters without games are dimmed; '#' finds 1942
s.SetText(s, 'zzz'); s._scripts.OnTextChanged(s, True)
shelf.letters.M.Click(shelf.letters.M)
assert s.GetText(s) == '' and shelf.count() == 120
firstM = [t for t in titles if key(t)[0] == 'm'][0]
assert firstM in tile_titles(), (firstM, tile_titles())
assert shelf.letters.Q._alpha < 0.5 and shelf.letters.X._alpha < 0.5 and shelf.letters.M._alpha == 1
shelf.letters['#'].Click(shelf.letters['#'])
assert '1942' in tile_titles(), tile_titles()

# covers and the cartridge stand-in
shelf.jump('A')
for t in shelf.tiles.values():
    if not t._shown: continue
    g = t.game
    if g.cover:
        assert t.cover._tex == g.cover and t.cover._tc == L.table_from([0, 0.75, 0, 1]) or list(t.cover._tc.values()) == [0, 0.75, 0, 1], list(t.cover._tc.values())
        assert not t.cart._shown
    else:
        assert t.cart._shown and 'cart' in t.cart._tex and t.label._text == g.title and not t.cover._shown
    assert t.tag._text == ('SNES' if g.system == 'SNES' else '')

# clicking a tile picks that game
t0 = [t for t in shelf.tiles.values() if t._shown][1]
t0.Click(t0)
assert picked == [t0.game.title], picked

# old single-game folders notice
assert '2 old single-game folders' in shelf.notice._text, shelf.notice._text
shelf.setGames(lua_games, L.table_from([]))
assert not shelf.notice._shown
print('SHELF TEST PASSED')
