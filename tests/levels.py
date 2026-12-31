"""Run the 8086 level reader with a simulated DOS file and real NASM output."""
from pathlib import Path
from struct import iter_unpack, pack, unpack, unpack_from
from subprocess import run
from tempfile import TemporaryDirectory
from types import SimpleNamespace

from unicorn import Uc, UC_ARCH_X86, UC_MODE_16, UC_HOOK_INTR, UC_HOOK_INSN
from unicorn.x86_const import (
    UC_X86_INS_OUT, UC_X86_REG_AX, UC_X86_REG_BX, UC_X86_REG_CX, UC_X86_REG_DX,
    UC_X86_REG_EFLAGS, UC_X86_REG_ES, UC_X86_REG_IP, UC_X86_REG_SP,
)

root = Path(__file__).resolve().parents[1]
names = """load_starting_level start_selected_game direct_start load_level level_filename level_buffer level_end terrain_ptr terrain_data_end
terrain_tile_ptr terrain_tile_start terrain_tile_end next_terrain_row level_events
next_event runbook_tick boss_active start_new_game seed_sprites_list_defaults
advance_level level_number level_text score lives tick_level_card ticks_elapsed LEVEL_TICKS
tick_player_respawn player_respawn_delay player_spawn_x player_spawn_y PLAYER_SPRITE_INDEX SPRITE_STRUCT_SIZE
clear_screen start_addr world_y sprites_list SPRITE_X SPRITE_VX SPRITE_VY SPRITE_COLLIDE asteroid seed""".split()
with TemporaryDirectory() as temp:
    asm = Path(temp) / "test.asm"
    out = Path(temp) / "test.bin"
    asm.write_text('%include "megafast.asm"\ndw ' + ",".join(names) + "\n")
    run(["nasm", "-f", "bin", asm, "-o", out], cwd=root, check=True)
    game = out.read_bytes()
    run(["nasm", "-f", "bin", "level1.asm", "-o", out], cwd=root, check=True)
    level = out.read_bytes()
    run(["nasm", "-f", "bin", "level2.asm", "-o", out], cwd=root, check=True)
    level2 = out.read_bytes()
    run(["nasm", "-f", "bin", "level3.asm", "-o", out], cwd=root, check=True)
    level3 = out.read_bytes()
    run(["nasm", "-f", "bin", "level4.asm", "-o", out], cwd=root, check=True)
    level4 = out.read_bytes()

levels = {1: level, 2: level2, 3: level3, 4: level4}

sym = SimpleNamespace(**dict(zip(names, unpack("<"+"H"*len(names), game[-2*len(names):]))))
cpu = Uc(UC_ARCH_X86, UC_MODE_16)
cpu.mem_map(0, 0x100000)
cpu.mem_write(256, game)
cpu.reg_write(UC_X86_REG_ES, 0x2000)
assert sym.level_buffer >= 256 + len(game)


def word(ptr):
    return int.from_bytes(cpu.mem_read(ptr, 2), "little")


def call(addr, ax=0):
    cpu.reg_write(UC_X86_REG_SP, 0xff00)
    cpu.mem_write(0xff00, pack("<H", 0xfff0))
    cpu.reg_write(UC_X86_REG_AX, ax)
    cpu.emu_start(addr, 0xfff0, count=500000)
    assert cpu.reg_read(UC_X86_REG_IP) == 0xfff0
    return not (cpu.reg_read(UC_X86_REG_EFLAGS) & 1)


# The clear must cover both 8 KiB banks, including off-screen bytes,
# without touching memory before or after the CGA aperture.
video = 0x20000
for offset in (0, 40, 2048, 4095):
    cpu.mem_write(sym.start_addr, pack("<H", offset))
    cpu.mem_write(video-1, b"\xa5" * (16384+2))
    call(sym.clear_screen)
    assert cpu.mem_read(video, 16384) == bytes(16384), offset
    assert cpu.mem_read(video-1, 1) == cpu.mem_read(video+16384, 1) == b"\xa5"
    assert word(sym.start_addr) == offset


def load(blob, entry=sym.load_level, filename=b"LEVEL1.BIN\0"):
    calls = []

    def dos(cpu, number, _):
        assert number == 0x21
        op = cpu.reg_read(UC_X86_REG_AX)
        ptr = cpu.reg_read(UC_X86_REG_DX)
        flags = cpu.reg_read(UC_X86_REG_EFLAGS) & ~1
        calls.append(op >> 8)
        if op == 0x3d00:
            assert cpu.mem_read(ptr, 11) == filename
            if blob is None:
                flags |= 1
            cpu.reg_write(UC_X86_REG_AX, 5)
        else:
            assert cpu.reg_read(UC_X86_REG_BX) == 5
            if op >> 8 == 0x3f:
                contents = blob[:cpu.reg_read(UC_X86_REG_CX)]
                cpu.mem_write(ptr, contents)
                cpu.reg_write(UC_X86_REG_AX, len(contents))
            else:
                assert op >> 8 == 0x3e
        cpu.reg_write(UC_X86_REG_EFLAGS, flags)

    hook = cpu.hook_add(UC_HOOK_INTR, dos)
    cpu.reg_write(UC_X86_REG_DX, sym.level_filename)
    ok = call(entry)
    cpu.hook_del(hook)
    assert calls == ([0x3d] if blob is None else [0x3d, 0x3f, 0x3e])
    return ok


colors = []


def capture_colors(cpu, port, size, value, _):
    if port == 0x3D9:
        colors.append(value)


def check_colors(expected):
    assert colors.pop() == expected & 0x30  # level label on black
    ticks = (word(sym.ticks_elapsed) + sym.LEVEL_TICKS) & 0xffff
    cpu.mem_write(sym.ticks_elapsed, pack("<H", ticks))
    call(sym.tick_level_card)
    assert colors.pop() == expected  # gameplay
    assert not colors


cpu.hook_add(UC_HOOK_INSN, capture_colors, None, 1, 0, UC_X86_INS_OUT)
call(sym.seed_sprites_list_defaults)
magic, version, tile, terrain, actors, events, end, mine = unpack_from("<4s7H", level)
assert (magic, version, tile, end) == (b"MFLV", 2, 20, len(level))
# Exercise actual PSP tails, DOS opens, and the level card after startup.
cases = [(f" {d}", int(d, 16)) for d in "0123456789ABCDEFabcdef"]
cases += [(" \t2  ", 2), ("F", 15)]
cases += [(s, None) for s in ("", "  ", " 10", " 2 3", " G", " 0x2", " 3!", " -1")]
for tail, requested in cases:
    cpu.mem_write(0x80, bytes([len(tail)]) + tail.encode() + b"\r")
    number = 1 if requested is None else requested
    index = number if number in levels else (1 if number % 2 else 2)
    assert load(levels[index], sym.load_starting_level,
                f"LEVEL{index}.BIN\0".encode())
    assert cpu.mem_read(sym.direct_start, 1)[0] == (requested is not None)
    call(sym.start_selected_game)
    check_colors(0x30 if index in (2, 4) else 0x11)
    assert word(sym.level_number) == number
    label = f"LEVEL {number}\0".encode()
    assert cpu.mem_read(sym.level_text, len(label)) == label

assert load(level)
call(sym.start_new_game)
check_colors(0x11)
assert word(sym.terrain_ptr) == sym.level_buffer + terrain
assert word(sym.next_event) == sym.level_buffer + events
assert word(sym.terrain_tile_start) == sym.level_buffer + tile
assert word(sym.terrain_tile_end) == sym.level_buffer + terrain

# Compare the renderer's cursor with an independent scan of every terrain row.
cursor = terrain
rows = 0
while cursor < actors:
    span = 0
    while span < 308:
        span += level[cursor] & 127
        cursor += 1
    assert span == 308
    rows += 1
    if rows % 2 == 0:
        cpu.mem_write(sym.start_addr, pack("<H", (-40*(rows//2)) % 4096))
        call(sym.next_terrain_row)
        assert word(sym.terrain_ptr) == sym.level_buffer + cursor
        assert word(sym.terrain_tile_ptr) == sym.level_buffer + tile + rows*77 % (terrain-tile)
call(sym.next_terrain_row)
assert word(sym.terrain_ptr) == word(sym.terrain_data_end)
for frame in range(1, 2761):
    call(sym.runbook_tick, 2 if frame % 2 == 0 else 0)
    assert word(sym.world_y) == frame & ~1
assert cpu.mem_read(sym.boss_active, 1) == b"\x01"
assert word(sym.next_event) == word(sym.level_end)

# Drive actual level transitions with independently assembled files.
cpu.mem_write(sym.score, pack("<H", 1234))
cpu.mem_write(sym.lives, b"\x02")
for number in range(2, 11):
    index = number if number in levels else (1 if number % 2 else 2)
    blob = levels[index]
    load(blob, sym.advance_level, f"LEVEL{index}.BIN\0".encode())
    check_colors(0x30 if index in (2, 4) else 0x11)
    assert word(sym.level_number) == number
    label = f"LEVEL {number}\0".encode()
    assert cpu.mem_read(sym.level_text, len(label)) == label
    assert word(sym.score) == 1234 and cpu.mem_read(sym.lives, 1) == b"\x02"
    assert word(sym.world_y) == 0 and cpu.mem_read(sym.boss_active, 1) == b"\x00"
    t, r, a, e, end_offset = unpack_from("<5H", blob, 6)
    assert word(sym.terrain_tile_ptr) == sym.level_buffer + t
    assert word(sym.terrain_ptr) == sym.level_buffer + r
    assert word(sym.next_event) == sym.level_buffer + e
    assert word(sym.level_end) == sym.level_buffer + end_offset
    assert cpu.mem_read(sym.level_buffer+t, a-t) == blob[t:a]
    call(sym.next_terrain_row)
    call(sym.runbook_tick, 2)
    assert word(sym.world_y) == 2

# Level 3 triples the 68 asteroid attempts and chooses a direction once per spawn.
events3 = unpack_from("<H", level3, 12)[0]
rocks = [y for y, x, _ in iter_unpack("<3H", level3[events3:]) if x == 0xffff]
assert rocks == [i * 2700 // 204 for i in range(204)]
directions = set()
for seed in range(8):
    cpu.mem_write(0x80, b"\x02 3\r")
    assert load(level3, sym.load_starting_level, b"LEVEL3.BIN\0")
    call(sym.start_selected_game)
    check_colors(0x11)
    cpu.mem_write(sym.seed, pack("<H", seed))
    call(sym.runbook_tick)
    vx = word(sym.sprites_list + sym.SPRITE_VX)
    directions.add(vx)
    assert word(sym.sprites_list + sym.SPRITE_VY) == 1
    x = word(sym.sprites_list + sym.SPRITE_X)
    call(sym.runbook_tick)
    assert word(sym.sprites_list + sym.SPRITE_X) == (x + vx) & 0xffff
assert directions == {1, 0xffff}

# A failed boss encounter on level 3 must restore the first level.
load(level, sym.start_new_game)
check_colors(0x11)
assert word(sym.level_number) == 1 and word(sym.score) == 0
assert word(sym.next_event) == sym.level_buffer + events

# Place the spawn row at the last byte of a CGA bank, then obstruct
# the other bank across the wrap just before the clearance wait expires.
player = sym.sprites_list + sym.PLAYER_SPRITE_INDEX * sym.SPRITE_STRUCT_SIZE
state = player + sym.SPRITE_COLLIDE
cpu.mem_write(state, b"\x06")
cpu.mem_write(sym.player_respawn_delay, b"\x28")
offset = (8191 - word(sym.player_spawn_y)//2*80 - word(sym.player_spawn_x)//4)//2
cpu.mem_write(sym.start_addr, pack("<H", offset))
for _ in range(40):
    call(sym.tick_player_respawn)
assert cpu.mem_read(sym.player_respawn_delay, 1) == b"\x00"
cpu.mem_write(video + 8191, b"\x01")
for _ in range(25):
    call(sym.tick_player_respawn)
assert cpu.mem_read(state, 1) == b"\x06"
cpu.mem_write(video + 8191, b"\x00")
for _ in range(20):
    call(sym.tick_player_respawn)
cpu.mem_write(video + 8192 + 2, b"\x01")
call(sym.tick_player_respawn)
cpu.mem_write(video + 8192 + 2, b"\x00")
for _ in range(20):
    call(sym.tick_player_respawn)
    assert cpu.mem_read(state, 1) == b"\x06"
call(sym.tick_player_respawn)
assert cpu.mem_read(state, 1) == b"\x00"
assert word(player + sym.SPRITE_X) == word(sym.player_spawn_x)

# A different tile height, one RLE row, two templates and one placement.
a = 20 + 77 + 3
e = a + 32
short = (pack("<4s7HBB", magic, 2, 20, 97, a, e, e+6, a+16, 5, 1) + bytes(77)
         + bytes([127, 127, 54]) + level[actors:actors+16] + level[mine:mine+16]
         + pack("<HHH", 2, 80, a))
assert load(short)
call(sym.start_new_game)
check_colors(0x35)
call(sym.next_terrain_row)
assert word(sym.terrain_ptr) == word(sym.terrain_data_end)
assert word(sym.terrain_tile_ptr) == word(sym.terrain_tile_start)
call(sym.runbook_tick, 2)
assert word(sym.sprites_list) == sym.asteroid
assert word(sym.sprites_list+sym.SPRITE_X) == 80
assert word(sym.next_event) == word(sym.level_end)
# With the same seed, the first random X must repeat. Check both CGA banks,
# including wrap, and confirm that only the first byte vetoes a placement.
random_event = short[:e+2] + pack("<H", 0xffff) + short[e+4:]
for y, offset in [(0, 0), (1, 4095), (2, 4095)]:
    for blocked in (None, 0, 1):
        assert load(random_event)
        call(sym.start_new_game)
        check_colors(0x35)
        cpu.mem_write(sym.seed, bytes(2))
        cpu.mem_write(sym.start_addr, pack("<H", offset))
        if blocked is not None:
            address = (y%2)*8192 + (2*offset + (y//2)*80 + x//4 + blocked) % 8192
            cpu.mem_write(video + address, b"\x01")
        call(sym.runbook_tick, 2+y)
        assert word(sym.next_event) == word(sym.level_end)
        active = cpu.mem_read(sym.sprites_list + sym.SPRITE_COLLIDE, 1) == b"\x00"
        assert active == (blocked != 0)
        if blocked is None:
            x = word(sym.sprites_list + sym.SPRITE_X)
        elif active:
            assert word(sym.sprites_list + sym.SPRITE_X) == x

assert load(short)
call(sym.start_new_game)
check_colors(0x35)
cpu.mem_write(video + 80//4, b"\xff")
call(sym.runbook_tick, 2)
assert cpu.mem_read(sym.sprites_list + sym.SPRITE_COLLIDE, 1) == b"\x00"
assert load(short[:14] + pack("<H", e) + short[16:e])  # zero events

for bad in (None, level[:10], level[:-1], level+b"x", bytes(65535)):
    assert not load(bad)
for offset, value in [(0, 0), (4, 1), (18, 16), (18, 0x0200), (8, 21), (10, 65535), (12, events-1),
                      (16, actors+1), (terrain, 0), (actors+4, 65535),
                      (events+4, 0), (events+6, 65000)]:
    assert not load(level[:offset] + pack("<H", value) + level[offset+2:])
print(f"Level checks passed ({rows} rows, {(end-events)//6} events)")
