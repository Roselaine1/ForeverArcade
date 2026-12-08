# Drives the converter page in headless Chromium. Games are public test ROMs (christopherpow/nes-test-roms,
# cloned next to the repo); covers are pictures this test draws; online box art is served by a faked fetch.
# usage: test_converter_page.py [<ForeverArcade.lua with learned SNES notes>]
import sys, os, io, zipfile, asyncio, base64, json, shutil, tempfile
from PIL import Image
from playwright.async_api import async_playwright
HERE = os.path.dirname(os.path.abspath(__file__))
PAGE = 'file://' + os.path.abspath(os.path.join(HERE, '..', 'ForeverArcade ROM Converter.html'))
TR = os.path.abspath(os.path.join(HERE, '..', '..', 'nes-test-roms'))
svfile = sys.argv[1] if len(sys.argv) > 1 else None
sys.path.insert(0, HERE)


def crc(b):
    import zlib
    return '%08X' % (zlib.crc32(b) & 0xFFFFFFFF)


def png(color, size=(60, 80)):
    out = io.BytesIO(); Image.new('RGB', size, color).save(out, 'PNG'); return out.getvalue()


ROMS = {  # file name in the games folder -> public test ROM
    'Moon Game (USA).nes': 'ny2011/ny2011.nes',
    'sub/deeper/sun.nes': 'apu_mixer/dmc.nes',
    'Star Game (USA).nes': 'apu_mixer/triangle.nes',
    'Zip Game.nes': 'branch_timing_tests/1.Branch_Basics.nes',
    'The Legend of Moss.nes': 'apu_mixer/noise.nes',
    'sub/copy of moon.nes': 'ny2011/ny2011.nes',     # same contents as Moon Game: skipped
}
data = {k: open(os.path.join(TR, v), 'rb').read() for k, v in ROMS.items()}
games_dir = tempfile.mkdtemp(prefix='fa_games_')
for k, b in data.items():
    os.makedirs(os.path.dirname(os.path.join(games_dir, k)), exist_ok=True)
    open(os.path.join(games_dir, k), 'wb').write(b)
os.makedirs(os.path.join(games_dir, 'pictures'))
open(os.path.join(games_dir, 'pictures', 'moon game (usa).PNG'), 'wb').write(png((255, 0, 0)))   # your own picture

# made-up libretro game list: "sun.nes" is "Sun Game (USA)" (headerless CRC), Moss is listed as "Legend of Moss, The (USA)"
sun_crc = crc(data['sub/deeper/sun.nes'][16:])
moss_crc = crc(data['The Legend of Moss.nes'])
DAT = ('clrmamepro (\n\tname "x"\n)\n\n'
       'game (\n\tname "Sun Game (USA)"\n\trom ( name "Sun Game (USA).unh" size 1 crc %s )\n)\n'
       'game (\n\tname "Legend of Moss, The (USA)"\n\trom ( name "x.nes" size 1 crc %s )\n)\n') % (sun_crc, moss_crc)
FAKE_NET = {
    'dat:NES': DAT,
    'Sun Game (USA)': base64.b64encode(png((0, 255, 0))).decode(),
    'Legend of Moss, The (USA)': base64.b64encode(png((0, 0, 255), (90, 60))).decode(),
    'Star Game (Europe)': 'ERROR',          # listed in the tree, but the download keeps failing
    'tree': ['Sun Game (USA)', 'Star Game (Europe)', 'Star Game (Japan)', 'Legend of Moss, The (USA)'],
}
FAKE_FETCH = r'''
(net) => { window.faNetLog = [];
  window.faTest.setFetch(async (url) => {
    window.faNetLog.push(url);
    const ok = (body, type) => new Response(body, { status: 200, headers: { 'content-type': type } });
    if (url.includes('libretro-database')) return url.includes('Super') ? new Response('', { status: 404 }) : ok(net['dat:NES'], 'text/plain');
    if (url === 'https://api.github.com/boxtree') return ok(JSON.stringify({ tree: net.tree.map(n => ({ path: n.replace(/[&*/:`<>?\\|"]/g, '_') + '.png', type: 'blob' })) }), 'application/json');
    if (url.includes('api.github.com')) {
      if (url.endsWith('/git/trees/master')) return ok(JSON.stringify({ tree: [{ path: 'Named_Boxarts', type: 'tree', url: 'https://api.github.com/boxtree' }] }), 'application/json');
      return new Response('', { status: 404 });
    }
    const m = /Named_Boxarts\/(.*)\.png$/.exec(url);
    const name = m && decodeURIComponent(m[1]);
    for (const k of Object.keys(net)) if (k.replace(/[&*/:`<>?\\|"]/g, '_') === name) {
      if (net[k] === 'ERROR') throw new TypeError('Failed to fetch');
      const b = Uint8Array.from(atob(net[k]), c => c.charCodeAt(0));
      return new Response(b, { status: 200, headers: { 'content-type': 'image/png' } });
    }
    return new Response('', { status: 404 });
  });
}'''

# a fake File System Access directory (games folder and AddOns folder), kept in page memory
FAKE_FS = r'''
(spec) => {
  class FH { constructor(name, data) { this.kind = 'file'; this.name = name; this.data = data; }
    async getFile() { return new File([this.data], this.name); }
    async createWritable() { const me = this, parts = [];
      return { async write(d) { parts.push(d instanceof Blob ? new Uint8Array(await d.arrayBuffer()) : d); },
               async close() { let n = 0; for (const p of parts) n += p.length; const o = new Uint8Array(n); let i = 0;
                 for (const p of parts) { o.set(p, i); i += p.length; } me.data = o; } }; } }
  class DH { constructor(name) { this.kind = 'directory'; this.name = name; this.kids = new Map(); this.perm = 'prompt'; }
    async queryPermission() { return this.perm; } async requestPermission() { this.perm = 'granted'; return 'granted'; }
    async *entries() { for (const [k, v] of this.kids) yield [k, v]; }
    async *values() { for (const v of this.kids.values()) yield v; }
    async getDirectoryHandle(n, o) { let d = this.kids.get(n);
      if (!d) { if (!(o && o.create)) throw new DOMException('no ' + n, 'NotFoundError'); d = new DH(n); d.perm = 'granted'; this.kids.set(n, d); }
      if (d.kind !== 'directory') throw new DOMException('not a folder', 'TypeMismatchError'); return d; }
    async getFileHandle(n, o) { let f = this.kids.get(n);
      if (!f) { if (!(o && o.create)) throw new DOMException('no ' + n, 'NotFoundError'); f = new FH(n, new Uint8Array(0)); this.kids.set(n, f); }
      return f; }
    async removeEntry(n) { if (!this.kids.delete(n)) throw new DOMException('no ' + n, 'NotFoundError'); } }
  const put = (root, path, bytes) => { const parts = path.split('/'); let d = root;
    for (const p of parts.slice(0, -1)) { if (!d.kids.has(p)) d.kids.set(p, new DH(p)); d = d.kids.get(p); }
    d.kids.set(parts[parts.length - 1], new FH(parts[parts.length - 1], bytes)); };
  const games = new DH('My NES games'), addons = new DH('AddOns');
  for (const [p, b64] of Object.entries(spec.games)) put(games, p, Uint8Array.from(atob(b64), c => c.charCodeAt(0)));
  for (const p of spec.addons) put(addons, p, new TextEncoder().encode('x'));
  window.faFake = { games, addons,
    list(d, pre) { const out = []; for (const [k, v] of (d || addons).kids) { const p = (pre || '') + k;
      if (v.kind === 'file') out.push(p); else out.push(...this.list(v, p + '/')); } return out.sort(); },
    read(d, path) { let x = d; for (const p of path.split('/')) x = x.kids.get(p); return x && x.data; } };
  window.faTest.setDirs(games, addons);
}'''


async def rows(pg):
    return await pg.evaluate('''() => [...document.querySelectorAll('#table tbody tr')].map(tr =>
        [...tr.children].map(td => (td.querySelector('input') ? td.querySelector('input').value : td.textContent).trim()
          + (td.querySelector('img') ? ' [img]' : '')).join(' | '))''')


async def main():
    async with async_playwright() as p:
        b = await p.chromium.launch()
        pg = await b.new_page(accept_downloads=True)
        errors = []
        pg.on('pageerror', lambda e: errors.append(str(e)))
        await pg.goto(PAGE)

        # 1. the real libretro game list can be downloaded from a local page (text only; no art is fetched)
        st = await pg.evaluate('''async () => (await fetch(FA_LIBRETRO.NES.dat)).status''')
        print('libretro NES game list from file://:', st)
        assert st == 200

        # 2. choosing a whole games folder (with subfolders) and a picture of your own
        await pg.evaluate(FAKE_FETCH, FAKE_NET)
        await pg.set_input_files('#folder', games_dir)
        await pg.wait_for_selector('#table:not([hidden])')
        r = await rows(pg)
        print('\n'.join(r))
        assert len(r) == 6, r
        moon = [x for x in r if x.startswith('Moon Game')][0]
        assert '[img]' in moon and 'your picture' in moon, moon
        assert any('copy of moon' in x and 'same game as' in x for x in r), r
        assert await pg.is_hidden('#partial'), 'no partial-pick warning for a whole folder'

        # 3. find covers online (faked network)
        await pg.click('#covers')
        await pg.wait_for_function('document.querySelector("#status").textContent.includes("Covers:")', timeout=30000)
        r = await rows(pg)
        print('after online covers:\n' + '\n'.join(r))
        print('status:', await pg.inner_text('#status'))
        get = lambda pre: [x for x in r if x.startswith(pre)][0]
        assert 'found online' in get('Sun Game') and '[img]' in get('Sun Game'), r      # renamed from "sun"
        assert 'found online' in get('The Legend of Moss'), r
        assert "couldn't download" in get('Star Game'), r
        assert 'no cover found' in get('Zip Game'), r
        assert 'your picture' in get('Moon Game'), r                                       # yours wins
        net = await pg.evaluate('window.faNetLog')
        assert not any('Moon' in u for u in net), net
        assert sum('Star%20Game%20(Europe)' in u for u in net) == 2, net                   # one retry

        # 4. the zip of letter packs
        async with pg.expect_download() as d:
            await pg.click('#go')
        dl = await d.value
        await dl.save_as('/tmp/page_games.zip')
        z = zipfile.ZipFile('/tmp/page_games.zip')
        names = sorted(z.namelist())
        print('games zip:', names)
        folders = sorted({n.split('/')[0] for n in names})
        assert folders == ['ForeverArcade_Games_L', 'ForeverArcade_Games_M', 'ForeverArcade_Games_S', 'ForeverArcade_Games_Z'], folders
        tocS = z.read('ForeverArcade_Games_S/ForeverArcade_Games_S.toc').decode()
        assert '|NES|1|Star Game' not in tocS and '|NES|0|Star Game' in tocS and '|NES|1|Sun Game' in tocS, tocS
        tga = [n for n in names if n.endswith('.tga')]
        assert len(tga) == 3, tga                                                           # Moon, Sun, Moss
        t = z.read(tga[0]); assert len(t) == 18 + 256 * 256 * 3 and t[2] == 2 and t[16] == 24
        moon_id = '%08x' % (__import__('zlib').crc32(data['Moon Game (USA).nes']) & 0xFFFFFFFF)
        mt = z.read('ForeverArcade_Games_M/Covers/%s.tga' % moon_id)
        assert tuple(mt[18:21]) == (0, 0, 255), mt[18:21]                                   # red picture, BGR

        # 5. the downloaded covers, to keep next to your games
        async with pg.expect_download() as d:
            await pg.click('#savecovers')
        dl = await d.value
        await dl.save_as('/tmp/page_covers.zip')
        cz = sorted(zipfile.ZipFile('/tmp/page_covers.zip').namelist())
        print('covers zip:', cz)
        assert cz == ['Forever Arcade covers/The Legend of Moss.png', 'Forever Arcade covers/sun.png'], cz

        # 6. choosing single files warns that letters are rebuilt from what's chosen
        await pg.reload()
        await pg.set_input_files('#files', os.path.join(games_dir, 'Zip Game.nes'))
        await pg.wait_for_selector('#partial:not([hidden])')

        # 7. Update my games, straight into a (fake) AddOns folder
        await pg.reload()
        await pg.evaluate(FAKE_FETCH, FAKE_NET)
        spec = {'games': {k: base64.b64encode(v).decode() for k, v in data.items()},
                'addons': ['ForeverArcade/ForeverArcade.toc', 'ForeverArcade_Games_Q/ForeverArcade_Games_Q.toc',
                           'ForeverArcade_GamesX/a.toc', 'ForeverArcade_Games_AB/a.toc', 'ForeverArcade_Moon/x.toc',
                           'ForeverArcade_Games_M/old.lua', 'ForeverArcade_Moon_Sound/s.lua']}
        spec['games']['pictures/Moon Game (USA).jpg'] = base64.b64encode(png((255, 0, 0))).decode()
        await pg.evaluate(FAKE_FS, spec)
        await pg.click('#update')
        await pg.wait_for_function('document.querySelector("#status").textContent.includes("Restart WoW")', timeout=60000)
        print('update status:', await pg.inner_text('#status'))
        after = await pg.evaluate('faFake.list()')
        print('AddOns now:', [a for a in after if not a.endswith('.lua')])
        assert 'ForeverArcade_Games_Q/ForeverArcade_Games_Q.toc' not in after            # stale letter removed
        assert 'ForeverArcade_Games_M/old.lua' not in after                              # pack replaced
        for keep in ('ForeverArcade/ForeverArcade.toc', 'ForeverArcade_GamesX/a.toc', 'ForeverArcade_Games_AB/a.toc',
                     'ForeverArcade_Moon/x.toc', 'ForeverArcade_Moon_Sound/s.lua'):
            assert keep in after, keep
        for f in ('ForeverArcade_Games_L', 'ForeverArcade_Games_M', 'ForeverArcade_Games_S', 'ForeverArcade_Games_Z'):
            assert f + '/' + f + '.toc' in after, f
        saved = await pg.evaluate('faFake.list(faFake.games)')
        assert 'Forever Arcade covers/sun.png' in saved and 'Forever Arcade covers/The Legend of Moss.png' in saved, saved
        # the remembered folders: a second update needs no picking
        assert await pg.evaluate('faTest.remembered()') == ['My NES games', 'AddOns']

        # 8. an AddOns folder without Forever Arcade in it is refused
        spec['addons'] = ['SomethingElse/x.toc']
        await pg.reload()
        await pg.evaluate(FAKE_FETCH, FAKE_NET)
        await pg.evaluate(FAKE_FS, spec)
        await pg.click('#update')
        await pg.wait_for_function('document.querySelector("#status").textContent.includes("ForeverArcade")', timeout=30000)
        print('wrong folder:', await pg.inner_text('#status'))
        assert await pg.evaluate('faFake.list()') == ['SomethingElse/x.toc']

        # 9. sound packs, when a SavedVariables file with learned notes is given
        if svfile:
            await pg.set_input_files('#svfile', svfile)
            await pg.wait_for_selector('#svtable:not([hidden])')
            async with pg.expect_download(timeout=600000) as d:
                await pg.click('#svgo')
            dl = await d.value
            await dl.save_as('/tmp/page_sound.zip')
            print('sound zip:', len(zipfile.ZipFile('/tmp/page_sound.zip').namelist()), 'files')
        assert not errors, errors
        await b.close()
    shutil.rmtree(games_dir)

asyncio.run(main())
print('CONVERTER PAGE TEST PASSED')
