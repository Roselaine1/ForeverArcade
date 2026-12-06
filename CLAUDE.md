# Notes for Claude (from Rose)

These apply to every chat that works on this repository. Read `DEVNOTES.md` first: it explains the layout, the emulator cores, SNES sound and how to test.

- **Rose updates her addons with GitHub Desktop** (Fetch origin, then Pull origin, then a game restart or `/reload`). There is no automatic updater, and she doesn't want one.
- **Never add anything that runs on its own or runs downloaded code**: no scheduled tasks, no background updaters, no `Invoke-RestMethod`/`irm` piped into `scriptblock`/`iex`, no hidden PowerShell, no `-ExecutionPolicy Bypass` installers. On 2026-12-01 an hourly updater built that way was blocked by Windows Defender as a Trojan. `ForeverArcade Transfer.bat` stays plain CMD (CRLF line endings, see `.gitattributes`).
- **Keep the addon installable from a GitHub Desktop clone.** The addon files (`ForeverArcade.toc`, `Core/`, `Snes/`, `UI/`, `Media/`, the converter page, the .bat, `README.txt`, `LICENSE`) sit at the top of the repo, so it is cloned straight into `_forever_\Interface\AddOns\ForeverArcade`. Dev folders are left out of the release zip by `.gitattributes` (`export-ignore`); add new dev-only files or folders there too. `Snes/` (addon) and `snes/` (dev scripts) differ only in case and share one folder on Windows: never give a file in one the same name as a file in the other.
- **Her games never go in the repo.** Converted games (`ForeverArcade_*` folders), SNES sound packs (`ForeverArcade_*_Sound`), ROM files (`.nes`, `.sfc`, `.smc`, ...), `.spc` dumps and her SavedVariables (`ForeverArcade.lua`) stay on her PC and are in `.gitignore`. Check `git status` before every commit.
- **Test only with public test ROMs and homebrew** (christopherpow/nes-test-roms, PeterLemon/SNES), cloned next to the repo, never inside it. Never use, ask for or upload her own game files.
- **Generated files are edited through their generators:** `Core/CPU.lua` comes from `tools/gen_cpu.py`, `Snes/SPC700.lua` from `tools/gen_spc700.py` (`python3 tools/gen_cpu.py Core/CPU.lua`, `python3 tools/gen_spc700.py Snes/SPC700.lua`).
- **After editing `converter/*.js`** (or the mapper list / SNES chip list) run `python3 tools/sync_converter.py`, which updates `ForeverArcade ROM Converter.html`.
- **Other chats push here too.** Fetch before you push, rebase your commits on top, and never force-push over someone else's work. The release workflow may add "Version x.y.z [skip ci]" commits after a push.
- The author is **Rose Laine**.
