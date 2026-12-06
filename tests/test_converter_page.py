# Drives the converter page in headless Chromium: converts a ROM, then builds a sound pack from a
# SavedVariables file, checking both downloads. usage: test_converter_page.py <rom> <ForeverArcade.lua>
import sys, os, zipfile, asyncio
from playwright.async_api import async_playwright
HERE = os.path.dirname(os.path.abspath(__file__))
PAGE = 'file://' + os.path.abspath(os.path.join(HERE, '..', 'ForeverArcade ROM Converter.html'))
rom, svfile = sys.argv[1], sys.argv[2]
async def main():
    async with async_playwright() as p:
        b = await p.chromium.launch()
        pg = await b.new_page(accept_downloads=True)
        errors = []
        pg.on('pageerror', lambda e: errors.append(str(e)))
        await pg.goto(PAGE)
        await pg.set_input_files('#files', rom)
        await pg.wait_for_selector('#table:not([hidden])')
        print('game row:', (await pg.inner_text('#table tbody')).replace('\t', ' | ').strip())
        async with pg.expect_download() as d:
            await pg.click('#go')
        dl = await d.value
        await dl.save_as('/tmp/page_games.zip')
        print('games zip:', zipfile.ZipFile('/tmp/page_games.zip').namelist())
        await pg.set_input_files('#svfile', svfile)
        await pg.wait_for_selector('#svtable:not([hidden])')
        print('sound row:', (await pg.inner_text('#svtable tbody')).replace('\t', ' | ').strip())
        async with pg.expect_download(timeout=600000) as d:
            await pg.click('#svgo')
        dl = await d.value
        await dl.save_as('/tmp/page_sound.zip')
        names = zipfile.ZipFile('/tmp/page_sound.zip').namelist()
        print('sound zip:', len(names), 'files, e.g.', names[:3])
        print('status:', await pg.inner_text('#svprog'))
        assert not errors, errors
        await b.close()
asyncio.run(main())
print('CONVERTER PAGE TEST PASSED')
