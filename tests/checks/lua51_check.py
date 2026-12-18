# WoW runs Lua 5.1; the test harness runs a newer Lua, so code that only newer Lua understands passes
# the tests and then fails in the game. This catches the usual ones in the addon's own files, and the
# game-client APIs Forever's client blocks addons from.
# Usage: python3 lua51_check.py <addon folder> [folder to skip ...]
# Looks at every .lua file under the folder except tests and dev tools (tests, test, dev, tools,
# spike, snestools) and any extra folders named. If luac5.1 is installed it also compiles each file
# with the real Lua 5.1, which catches every newer-Lua syntax.
# The one copy of this file is StealthCombatUI/shared/checks: edit it there and copy it
# out with shared/sync.py.
import re, sys, os, shutil, subprocess
root = sys.argv[1] if len(sys.argv) > 1 else "."
SKIP = {".git", "tests", "test", "dev", "tools", "spike", "snestools", "node_modules"} | set(sys.argv[2:])
FILES = []
for d, dirs, files in os.walk(root):
    dirs[:] = sorted(x for x in dirs if x not in SKIP and os.path.relpath(os.path.join(d, x), root) not in SKIP)
    FILES += [os.path.join(d, f) for f in sorted(files) if f.endswith(".lua")]
CHECKS = [
    (re.compile(r"\bgoto\s+\w+"), "goto (Lua 5.2+)"),
    (re.compile(r"::\w+::"), "a ::label:: (Lua 5.2+)"),
    (re.compile(r"[^/\-]//[^/]"), "// integer division (Lua 5.3+)"),
    (re.compile(r"math\.atan\([^()]*,"), "math.atan with two arguments (use math.atan2 in Lua 5.1)"),
    (re.compile(r"\butf8\."), "the utf8 library (Lua 5.3+)"),
    (re.compile(r"\btable\.unpack\b"), "table.unpack (Lua 5.2+; use unpack)"),
    (re.compile(r"[^=~<>]\s(&|\||~|<<|>>)\s[^=]"), "a bitwise operator (Lua 5.3+; use bit.band etc.)"),
    # not Lua but the game client: Forever's client blocks addons from the combat log, and blames the
    # addon ("blocked from an action only available to the Blizzard UI") just for registering it
    (re.compile(r"COMBAT_LOG_EVENT|CombatLogGetCurrentEventInfo"), "the combat log (this client blocks addons from it)"),
    # gsub returns the text and a count; as the last argument of a UI call the count goes along too
    # (SetText took it as a colour: "bad argument #2 to 'SetText'"). Wrap it in brackets.
    (re.compile(r"[:.](SetText|AddLine|AddDoubleLine|SetFormattedText|Print)\([^()]*:gsub\([^()]*\)\)"), "gsub's count passed into a UI call (wrap the gsub in brackets)"),
]
bad = 0
for path in FILES:
    for n, line in enumerate(open(path, encoding="utf-8", errors="replace"), 1):
        if "lua51-ok" in line:  # a line that knowingly handles newer Lua (e.g. a guarded fallback)
            continue
        code = re.sub(r'"(\\.|[^"\\])*"|\'(\\.|[^\'\\])*\'', '""', line.split("--", 1)[0])
        for rx, what in CHECKS:
            if rx.search(code):
                print("%s:%d: %s: %s" % (path, n, what, line.strip()[:100]))
                bad += 1
# A local function called before the line that declares it: in Lua that call looks up a global of the
# same name, which is nil, so it errors in the game (this broke the BRD route three times). Fine when
# a "local Name" line forward-declares it first, or the call sits inside a function only run later
# after the declaration... which this simple check can't tell, so it only looks at calls above the
# declaration that aren't preceded by a forward declaration.
for path in FILES:
    lines = [re.sub(r'"(\\.|[^"\\])*"|\'(\\.|[^\'\\])*\'', '""', l.split("--", 1)[0])
             for l in open(path, encoding="utf-8", errors="replace")]
    for n, line in enumerate(lines):
        m = re.match(r"\s*local\s+function\s+(\w+)", line)
        if not m:
            continue
        name = m.group(1)
        # already a name in scope by then: a local of that name, an earlier local function, or a parameter
        known = re.compile(r"^\s*local\s+[\w\s,]*\b%s\b|\bfunction\b[^(]*\([^)]*\b%s\b" % (name, name))
        use = re.compile(r"(?<![\w.:])%s\s*\(" % name)
        for k in range(n):
            if known.search(lines[k]):
                break
            if use.search(lines[k]) and not re.search(r"function\s+%s\b" % name, lines[k]):
                print("%s:%d: %s() is used before line %d declares it (it'll be nil in the game)" % (path, k + 1, name, n + 1))
                bad += 1
                break
# A second "local function Name" in the same scope: the second hides the first from there on, so
# code below that meant the first quietly calls the second (BRDRoute's Flatten, 2026-12-16).
# luacheck knows the scopes (a copy inside a do ... end block is fine); without it this is skipped.
if shutil.which("luacheck"):
    r = subprocess.run(["luacheck", "--codes", "--only", "411", "--formatter", "plain", "-q"] + FILES,
                       capture_output=True, text=True)
    for line in r.stdout.splitlines():
        m = re.match(r"(.+?):(\d+):\d+: \(W411\) variable '(\w+)' was previously defined on line (\d+)", line)
        if m and re.match(r"\s*local\s+function\s+" + m.group(3) + r"\b",
                          open(m.group(1), encoding="utf-8", errors="replace").readlines()[int(m.group(2)) - 1]):
            print("%s:%s: a second local function %s() in the same scope (the first is at line %s): rename one"
                  % (m.group(1), m.group(2), m.group(3), m.group(4)))
            bad += 1
luac = shutil.which("luac5.1")
if luac:
    for path in FILES:
        r = subprocess.run([luac, "-p", path], capture_output=True, text=True)
        if r.returncode:
            print(r.stderr.strip()); bad += 1
print("lua 5.1 check:", "ok" if not bad else "%d problem(s)" % bad)
sys.exit(1 if bad else 0)
