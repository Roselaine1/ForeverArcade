# Loads Forever Arcade (and converter-made game addons, if a folder is given) into the
# mocked WoW client. Used by the UI tests and the screenshot script.
import os, re, glob
from lupa import lua51
HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.join(HERE, '..')


def load(pw=1920, ph=1080, ui=1.0, data=None, db=None):
    L = lua51.LuaRuntime(unpack_returned_tuples=True)
    L.execute(open(os.path.join(HERE, 'wowmock.lua')).read())
    G = L.globals()
    G.MOCK.setScreen(pw, ph, ui)
    FA = L.eval('{}')
    loader = L.eval('function(src, name) local f, e = loadstring(src, name); if not f then error(e) end; return f end')
    for line in open(os.path.join(ADDON, 'ForeverArcade.toc')).read().splitlines():
        line = line.strip()
        if line and not line.startswith('#'):
            loader(open(os.path.join(ADDON, line.replace('\\', '/'))).read(), '@' + line)('ForeverArcade', FA)
    titles = register_data(L, loader, data)
    if db is not None:
        G.ForeverArcadeDB = L.table_from(db, recursive=True)
    G.MOCK.fire('ADDON_LOADED', 'ForeverArcade')
    return L, G, FA, titles


def register_data(L, loader, data):
    """Adds converter-made addons (letter packs or old single-game folders) under `data` to MOCK.addons.
    Loading one runs every .lua file its TOC lists, in order. Returns the game titles found."""
    titles = []
    chain = L.eval('function(list) return function() for _, f in ipairs(list) do f() end end end')
    for tocp in sorted(glob.glob((data or '/nonexistent') + '/*/*.toc')):
        meta, files = {}, []
        for line in open(tocp, encoding='utf-8'):
            line = line.strip()
            m = re.match(r'## ([\w-]+): (.*)', line)
            if m: meta[m.group(1)] = m.group(2)
            elif line and not line.startswith('#'): files.append(line)
        folder = os.path.dirname(tocp)
        name = os.path.basename(folder)
        lds = [loader(open(os.path.join(folder, f), encoding='utf-8').read(), '@' + name + '/' + f) for f in files]
        L.execute('MOCK.addons[#MOCK.addons + 1] = {}')
        a = L.eval('MOCK.addons[#MOCK.addons]')
        a.name = name; a.meta = L.table_from(meta); a.load = chain(L.table_from(lds))
        if 'X-FA-Game' in meta: titles.append(meta['X-FA-Game'])
        for k in range(1, int(meta.get('X-FA-Count', 0)) + 1):
            titles.append(meta['X-FA-G%d' % k].split('|', 3)[3])
    return titles


def library_titles(G):
    """Every game title on the shelf (the shelf only builds the tiles that fit, so this asks the shelf)."""
    shelf = G.ForeverArcadeFrame.shelf
    shelf.filter('')
    out = []
    n = shelf.count()
    shelf.jump('#')
    first = 0
    while True:
        for t in shelf.tiles.values():
            if t._shown and t.game and t.game.title not in out: out.append(t.game.title)
        before = shelf.first()
        shelf.scroll(1)
        if shelf.first() == before: break
    shelf.scroll(-10 ** 6)
    return out


def pick(G, title):
    """Clicks the shelf tile of the game with this title (searching for it first, as a player would)."""
    shelf = G.ForeverArcadeFrame.shelf
    shelf.filter(title)
    for t in shelf.tiles.values():
        if t._shown and t.game and t.game.title == title:
            shelf.filter('')
            return t.Click(t)
    raise AssertionError('game not on the shelf: %s' % title)


class ShelfLib:
    """The shelf as a {title: tile} lookup for tests: looking a game up searches for it and returns its tile."""
    def __init__(self, G): self.G = G
    def keys(self): return library_titles(self.G)
    def __iter__(self): return iter(self.keys())
    def __contains__(self, title): return title in self.keys()
    def __getitem__(self, title):
        shelf = self.G.ForeverArcadeFrame.shelf
        shelf.filter(title)
        for t in shelf.tiles.values():
            if t._shown and t.game and t.game.title == title: return t
        raise KeyError(title)


def tick(G, seconds, dt=1 / 60):
    n = int(round(seconds / dt))
    for _ in range(n):
        G.MOCK.tick(dt)
