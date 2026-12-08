# Static checks of "Install games.bat" (it can only run on Windows): plain CMD with CRLF line endings,
# nothing downloaded or run in the background, and it only ever removes the letter folders.
# Run: python3 tests/test_install_bat.py
import os, re
HERE = os.path.dirname(os.path.abspath(__file__))
raw = open(os.path.join(HERE, '..', 'Install games.bat'), 'rb').read()
assert b'\r\n' in raw and b'\n' not in raw.replace(b'\r\n', b''), 'needs CRLF line endings'
s = raw.decode('ascii')
for bad in ('powershell', 'irm ', 'iex', 'Invoke-', 'schtasks', 'curl', 'bitsadmin', 'start /min', 'ExecutionPolicy'):
    assert bad.lower() not in s.lower(), bad
removals = [l.strip() for l in s.splitlines() if re.search(r'\b(rd|rmdir|del)\b', l, re.I)]
for l in removals:
    assert 'ForeverArcade_Games_?' in l or '%LIST%' in l, l     # letter folders, or its own temp list
assert 'tar -xf "%ZIP%" -C "%ADDONS%"' in s
assert s.index('findstr /r /v') < s.index('rd /s /q'), 'the zip is checked before anything is removed'
assert 'ForeverArcade\\ForeverArcade.toc' in s
print('INSTALL BAT TEST PASSED')
