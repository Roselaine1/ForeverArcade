# Speed, round 2: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Remove the remaining big costs per emulated frame, with results identical to the current
emulator. The techniques must carry over to future systems.

**Why:** Rose asked to "do the rest of the speed gains, carry it forward for future profiles".
She plays on breaks, on a 4K TV and on a work laptop.

**Measured costs** (desktop Lua 5.1, public ROMs, `tests/nes_profile.py`, `tests/snes_profile.py`):
- **NES:** the CPU takes 3.1-4.3 ms per frame in every game. A scrolling picture takes another
  6-7 ms (BladeBuster, apocalypse, scrolltest).
- **SNES:** the main CPU and the rest take 4-5 ms; the sound CPU takes 1.7-2.2 ms (Axel-F,
  ItaloTest).
- **SNES picture in MonsterFarmJump:** up to 68 ms per frame while the screen changes. That game is
  hi-res mode 5. Any OAM, VRAM or CGRAM write redraws every line (one global `memVer`).

**Spec (Rose's words + constraints):**
- Output stays identical: CPU registers, RAM, frame buffers and sound events, compared frame by
  frame with the speed-ups on and off.
- No change to saves.
- Lua 5.1 only. `loadstring` is fine in WoW.
- Generated files are edited through their generators (`tools/gen_cpu.py`, `tools/gen_spc700.py`).

## Global Constraints
- Each speed-up has an off switch (a field on the machine or module) that the equivalence tests use.
- Public test ROMs and homebrew only.
- Tests: `test_nestest`, `test_mappers`, `test_input`, `test_line_cache`, `test_wow`,
  `test_monitor`, `test_volume`, and the SNES BANK batch. All must stay green.

## Review Focus
1. **Self-modifying or RAM code** on NES (code in $0000-$07FF or $6000-$7FFF): it must be
   interpreted, never cached.
2. **Bank switches in the middle of a block** (a write to $8000+): the block must end after it,
   and cache keys use the physical PRG offset.
3. **Loops that poll time-dependent registers** must never be skipped by idle detection:
   - SNES $4212, $2137, $213C/D, APU ports $2140-3 (the sound CPU catches up);
   - NES $2007, $4016/7, mapper read hooks.
4. **An NMI or IRQ due mid-slice** (a write to $2000 with vblank set, a mapper IRQ ack): no
   skipping past it.
5. **Save state taken mid-block or mid-skip**: state must stay consistent (blocks only run whole;
   skips only change `cyc`).

---

### Task 1: 6502 block recompiler with idle-loop skip
**Files:**
- Modify: `tools/gen_cpu.py`, which regenerates `Core/CPU.lua`.
- Create: `tests/test_cpu_jit.py`.

**Interfaces:**
- `cpu.jit` (default true) and `cpu.idle` (default true) turn the two speed-ups on and off.
- The bus passes `FA.NewCPU(read, write, bus)` where `bus = { ram = ram, prgOff = prgOff, prg = prg }`.
  When `bus` is nil, the CPU stays interpreter-only.
- The bus increments `bus.volatile` on volatile reads and `bus.ioWrites` on writes outside RAM.
**Blocks:**
- Code is compiled only from $8000-$FFFF, and a block never crosses an 8 KB slot.
- The cache key is PC * 2^22 + physical PRG index.
- A block ends at:
  - a branch, JMP, JSR, RTS, RTI or BRK;
  - CLI, SEI or PLP;
  - any store that is not a constant RAM address (it ends after the store);
  - a KIL or an unknown opcode;
  - at most 24 instructions.
- A block runs only if `cyc + maxCycles <= target`; otherwise the interpreter steps to the
  boundary. That keeps instruction boundaries the same as the interpreter's.
**Idle skip:**
- It applies when a block exits to its own start with all registers and flags equal to the
  previous exit, and with no writes or volatile reads during the iteration.
- It skips `k = floor((target - cyc) / iter)` iterations, `cyc += k * iter`.
- It never skips while an NMI or IRQ is pending.
- [x] Test: run interpreter-only and jit+idle machines in lockstep on ~60 public ROMs for 600
  frames, with button presses. After every frame, compare registers, cycles, RAM, PRG-RAM and the
  frame buffer. Also nestest with jit on.
- [x] Implement, run, profile, commit.

### Task 2: SNES main CPU idle skip
**Files:**
- Modify: `Snes/CPU65816.lua` (its run loop) and `Snes/SNES.lua` (volatile reads).
- Test: `tests/test_snes_idle.py`.

**What it does:**
- Single-block self-loops are detected at block exit, as in Task 1.
- `cpu.idle` is the off switch.
- The bus marks these reads as volatile: $2137, $213C, $213D, $4212, $2140-$2143, $4016-$4017,
  and $213F (it resets the counter latch). Any DMA started by a write also stops the skip
  (writes already do).
- [ ] Test: on/off lockstep over the PeterLemon PPU, CPU, BANK, SPC700 and Games ROMs. Compare
  WRAM, ARAM, registers, the frame buffer, and the sound-event queue.

### Task 3: SPC700 idle skip with timer awareness
**Files:**
- Modify: `tools/gen_spc700.py`, which regenerates `Snes/SPC700.lua`.
- Modify: `Snes/SNES.lua` (`spc.nextEvent`).

**What it does:**
- Backward taken branches check idle, like the NES interpreter path.
- Timer counter reads ($FD-$FF) count as "timer" volatile reads. A loop whose only volatile reads
  are timers may skip up to `spc.nextEvent()`, the next timer tick of an enabled timer.
- [ ] Test: the same lockstep as Task 2, plus SPC-only demos (Axel-F, ItaloTest, FFVIIPrelude).

### Task 4: NES scrolling: reuse decoded nametable rows
**Files:**
- Modify: `Core/PPU.lua`.
- Test: `tests/test_line_cache.py`, extended to cover the row buffers on and off.

**What it does:**
- A per-nametable, per-tile-row, per-fine-y 256(+8)-pixel buffer.
- It's keyed by the row's version, the attribute row, palVer, chrVer, mapVer and the CHR bank
  offsets.
- A background line copies two segments (for nametable wrap).
- The fast mapper path only; latch and exAttr mappers keep the old path.
- [ ] Test: identical frame buffers with the buffers on and off, over the line-cache ROM set plus
  the scrolling demos.

### Task 5: SNES PPU per-line invalidation
**Files:**
- Modify: `Snes/PPU.lua`.

**What it does:** the one global `memVer` is replaced by a per-line signature:
- register hash;
- CGRAM version;
- for each enabled BG, the tilemap row version and a char-data version;
- OBJ: the sprites on the line, each with its OAM version;
- line-independent things stay in the hash.
- [ ] Test: identical frame buffers on and off, over the PeterLemon PPU set and MonsterFarmJump.

### Task 6: Notes, carry-forward, release
- DEVNOTES "Speed checklist for a new system": which techniques there are, their off switches and
  the lockstep test pattern.
- Version bumps, full suite, push.

## Outcome (2026-12-07)
- **Done:** Tasks 1-5, all lockstep tests green. The 43 SNES picture-match scores are identical to
  1.8.0.
- **Not done:** the SNES picture cost for full redraws (mode 7 rotation, HDMA-scrolled lines) is
  per-pixel work that's left. A sprite layer separate from the background strips, or WoW-side
  scrolling of strip containers, would be the next big step. Both are larger renderer redesigns.
