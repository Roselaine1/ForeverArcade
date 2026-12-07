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
    titles = []
    for tocp in sorted(glob.glob((data or '/nonexistent') + '/*/*.toc')):
        meta = {}
        for line in open(tocp, encoding='utf-8'):
            m = re.match(r'## ([\w-]+): (.*)', line.strip())
            if m: meta[m.group(1)] = m.group(2)
        folder = os.path.dirname(tocp)
        name = os.path.basename(folder)
        ld = loader(open(os.path.join(folder, 'rom.lua'), encoding='utf-8').read(), '@' + name + '/rom.lua')
        L.execute('MOCK.addons[#MOCK.addons + 1] = {}')
        a = L.eval('MOCK.addons[#MOCK.addons]')
        a.name = name; a.meta = L.table_from(meta); a.load = ld
        titles.append(meta.get('X-FA-Game'))
    if db is not None:
        G.ForeverArcadeDB = L.table_from(db, recursive=True)
    G.MOCK.fire('ADDON_LOADED', 'ForeverArcade')
    return L, G, FA, titles


def tick(G, seconds, dt=1 / 60):
    n = int(round(seconds / dt))
    for _ in range(n):
        G.MOCK.tick(dt)
