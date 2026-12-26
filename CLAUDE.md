# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Is

**Superfast** — a horizontal-scrolling space shooter written in 8086 assembly language for the IBM PC, targeting CGA graphics (320×200 4-color mode). Runs as a DOS `.COM` file. The player ship flies through a cavern, shoots a laser, and fights waves of asteroids, alien ships, and a boss. Vibecoded with AI assistance as an experiment in LLM-driven low-level development.

## Build

```bat
rem Main game (run on Windows/DOS or inside emulator)
c:\nasm\nasm -f bin sfast.asm -o sfast.com -l sfast.lst

rem Keyboard scan code diagnostic tool
c:\nasm\nasm -f bin scancode.asm -o scancode.com
```

Both commands are also in `comp.bat` and `c_sc.bat`. NASM must be installed. Run the resulting `.com` files in **DOSBox** or **86Box** (or original CGA hardware).

There are no tests, linter, or CI pipeline.

## 8086 Assembly Constraints (Critical)

- **Only `BX` can be used as a memory displacement**: `mov cx, [bx+offset]` ✓ — `mov cx, [ax+offset]` ✗
- **Immediate shift counts > 1 require CL**: `shl ax, 3` is invalid on 8086 — use `mov cl, 3 / shl ax, cl`
- **CPU directive enforces this**: `CPU 8086` at the top of `sfast.asm` — NASM will error on newer instructions
- The code targets the real 4.77 MHz IBM PC 5150 instruction set, no 286/386 extensions

## Architecture

### File Layout

All source is assembled as a single flat binary. `sfast.asm` is the entry point and uses `%include` to pull in the other modules at the bottom of the file:

```
sfast.asm      — entry point, main game loop, scroll, terrain, laser, player, HUD
graphics.asm   — CGA drawing primitives (fill_rect, fill_rect_8px_aligned, text)
sprites.asm    — sprite struct constants, sprite data (bitmaps + initial list), cosine table
sounds.asm     — PC speaker frequency tables
rungine.asm    — wave/spawn engine (state machine tick)
runbook.asm    — wave schedule data + spawn profiles (data-only, no code)
scancode.asm   — standalone diagnostic, not included in the game
```

### CGA Scrolling Trick

The game scrolls by writing to the CGA CRTC start-address registers (ports `3D4h/3D5h`, registers `0Ch/0Dh`) rather than redrawing the screen. `start_addr` (in `sprites.asm`) is a word-unit offset: incrementing by 1 word (2 bytes) shifts the display 2 pixels to the right. It wraps at 40 words (= 80 bytes = one CGA scanline width).

Every video buffer address for a sprite or laser is computed as:
```
y_base[screen_y] + start_addr*2 + x_byte
```
`y_base` is a 200-entry precomputed table at the bottom of `sfast.asm` that accounts for CGA's interleaved even/odd scanline planes (even rows at `0x0000`, odd rows at `0x2000` within segment `B800h`).

The leftmost 12 pixels are reserved for the vertical score and life indicators. The left terrain wall and gameplay sprites begin at x=12.

### Sprite System

- Up to 32 sprites, each a 30-byte `SPRITE_ENTRY` struct (offsets defined as `SPRITE_*` equates in `sprites.asm`).
- Sprites 24–30 are the HUD (score digits + life indicators); sprite 31 is always the player.
- `SPRITE_VBUF_ADDR` caches the sprite's current byte address in CGA memory and is recomputed during updates.
- `sprites_drawn` records the address, dimensions, Y parity, and validity of each last-drawn sprite. `draw_sprites` erases that rectangle and immediately draws the current sprite before advancing to the next slot.
- `SPRITE_COLLIDE` is a state machine: 0 = alive, 1–5 = exploding frames, 6 = removed, 7 = off-screen/inactive.
- `SPRITE_MOVE_MODE 1` uses `cosine_table_40` (40-entry table in `sprites.asm`) to oscillate sprite Y sinusoidally while it moves linearly in X — used for alien ship weaving.
- Collision detection is coarse: the draw routine checks destination video bytes for non-zero values. With per-sprite redraw, other sprites may still be at their previous positions, and an erase can remove overlapping sprite or laser pixels.

### Wave Engine (rungine.asm / runbook.asm)

`runbook_defs` (in `runbook.asm`) defines a static table of wave entries. `runbook_rt` is the parallel runtime state. `runbook_tick` runs two passes each frame:
1. **Pass 1**: counts down delayed-arm timers, identifies the exclusive wave owner for this tick.
2. **Pass 2**: starts bursts (auto or armed), paces inter-spawn gaps, calls `runbook_spawn_kind`.

Wave kinds: `WAVE_KIND_ASTEROID (0)`, `WAVE_KIND_ALIEN (1)`, `WAVE_KIND_BOSS (2)`, `WAVE_KIND_STOP (3)`.
`WAVE_KIND_STOP` disables all non-boss waves (used before the boss appears).
See `rungine.txt` for a detailed state machine description.

### Main Loop Timing

- PIT timer runs at ~30 Hz (`CLOCK_TICKS EQU 39824`).
- The main loop polls `tick_flag` (set by INT 1Ch handler) rather than busy-waiting on the CRT retrace port.
- Horizontal scroll fires every 4th tick (`test [ticks_elapsed], 3`), giving a smooth 2-pixel-per-scroll-event movement. Boss fight suppresses scrolling.

### Sound

PC speaker driven via port `61h` (gate bit) and a software frequency divider. Sound data is frequency tables in `sounds.asm`. Only one sound plays at a time via a `sound_ptr` pointer updated by the `play_sound` macro.
