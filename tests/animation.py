"""Run with python3 tests/animation.py using NASM and the Unicorn Python package."""
from pathlib import Path
from struct import pack, unpack
from subprocess import run
from tempfile import TemporaryDirectory
from types import SimpleNamespace

from unicorn import Uc, UC_ARCH_X86, UC_MODE_16
from unicorn.x86_const import (
    UC_X86_REG_EFLAGS, UC_X86_REG_BX, UC_X86_REG_CX, UC_X86_REG_DI, UC_X86_REG_ES,
    UC_X86_REG_AX, UC_X86_REG_DX, UC_X86_REG_IP, UC_X86_REG_SI, UC_X86_REG_SP,
)

# Export addresses from the real program without shipping a test table in the COM.
names = """
init_sprites seed_sprites_list_defaults start_new_game advance_level level_card_active level_number
level_text ticks_elapsed tick_level_card LEVEL_TICKS world_y level_events
tick_boss_bursts burst_round draw_sprites erase_sprites
draw_sprite clear_sprite runbook_reset runbook_tick sprites_list next_event level_buffer bind_level
missile_right missile_left alien_ship alien_left alien_right boss_ship boss_active
asteroid asteroid_90 asteroid_180 asteroid_270 start_addr
explode_1 explode_2 explode_3 explode_4
thrust_left_1 thrust_left_2 thrust_left_3 thrust_right_1 thrust_right_2 thrust_right_3
player_respawn_delay lives update_animation set_facing eight
boss_hp BOSS_SLOT_INDEX SPRITE_Y mine_0 mine_1 mine_2 mine_3 score
advance_laser laser_x_arr laser_y_arr laser_active_arr LASER_Y_SPEED
SPRITE_STRUCT_SIZE SPRITE_TIMER SPRITE_PENDING SPRITE_X SPRITE_COLLIDE
SPRITE_VX SPRITE_FACING SPRITE_PIC_PTR PLAYER_SPRITE_INDEX FACE_FIXED
""".split()
source = """cpu 8086
%include "megafast.asm"
ANIMATION eight, HOLD, EIGHT_WAY
    FRAME 1, asteroid, asteroid_90, asteroid_180, asteroid_270, explode_1, explode_2, explode_3, explode_4
END_ANIMATION
dw """ + ",".join(names) + "\n"

with TemporaryDirectory() as temp:
    asm = Path(temp) / "test.asm"
    com = asm.with_suffix(".com")
    asm.write_text(source)
    run(["nasm", "-f", "bin", str(asm), "-o", str(com)],
        cwd=Path(__file__).resolve().parents[1], check=True)
    data = com.read_bytes()
    # Assemble the fixture in the level's address space, with the same actors.
    asm.write_text('''%include "level1.asm"
    dw 0, 100, rock
    dw 0, 36, rocket_right
    dw 0, 284, rocket_left
    dw 0, 148, invader_100
    dw 0, 144, boss
''')
    run(["nasm", "-f", "bin", str(asm), "-o", str(com)],
        cwd=Path(__file__).resolve().parents[1], check=True)
    raw = com.read_bytes()
    events, end = unpack("<HH", raw[12:16])
    fixture = raw[:14] + pack("<H", events+len(raw)-end) + raw[16:events] + raw[end:]

sym = SimpleNamespace(**dict(zip(names, unpack("<" + "H"*len(names), data[-2*len(names):]))))
cpu = Uc(UC_ARCH_X86, UC_MODE_16)
cpu.mem_map(0, 0x100000)


def word(addr):
    return int.from_bytes(cpu.mem_read(addr, 2), "little")


def byte(addr):
    return cpu.mem_read(addr, 1)[0]


def call(addr, ax=0):
    cpu.reg_write(UC_X86_REG_SP, 0xff00)
    cpu.mem_write(0xff00, pack("<H", 0xfff0))
    cpu.reg_write(UC_X86_REG_AX, ax)
    cpu.emu_start(addr, 0xfff0, count=200000)
    assert cpu.reg_read(UC_X86_REG_IP) == 0xfff0


def tick(delta=0):
    cpu.mem_write(sym.start_addr, pack("<H", (word(sym.start_addr)-20*delta) % 4096))
    call(sym.runbook_tick, delta)


cpu.mem_write(256, data)
cpu.mem_write(sym.level_buffer, fixture)
call(sym.bind_level, len(fixture))
assert not cpu.reg_read(UC_X86_REG_EFLAGS) & 1
call(sym.runbook_reset)
slots = [sym.sprites_list+i*sym.SPRITE_STRUCT_SIZE for i in range(32)]
rock, right, left, alien = slots[:4]
player = slots[sym.PLAYER_SPRITE_INDEX]
rocks = [sym.asteroid, sym.asteroid_90, sym.asteroid_180, sym.asteroid_270]
explosions = [sym.explode_1, sym.explode_2, sym.explode_3, sym.explode_4]
missiles = [
    (left, sym.missile_left, [sym.thrust_left_1, sym.thrust_left_2, sym.thrust_left_3]),
    (right, sym.missile_right, [sym.thrust_right_1, sym.thrust_right_2, sym.thrust_right_3]),
]
for frame in range(98):
    tick(2 if frame % 2 else 0)
    if 24 <= frame < 33:
        mine = slots[4]
        assert word(mine) == [sym.mine_0, sym.mine_1, sym.mine_2, sym.mine_3][(frame-24)//2 % 4]
        assert word(mine + sym.SPRITE_X) == 168
        assert word(mine + sym.SPRITE_Y) == 56 + 2*(frame-24) + 2*((frame-23)//2)
    if frame in (64, 97):
        assert word(slots[sym.BOSS_SLOT_INDEX] + sym.SPRITE_Y) == 128-frame
    if frame < 41:
        assert word(rock) == rocks[frame//3 % 4]
        x = word(alien + sym.SPRITE_X)
        if frame and x != previous:
            assert word(alien) == (sym.alien_right if x > previous else sym.alien_left)
        previous = x
    for slot, idle, flames in missiles:
        expected = idle if frame < 90 else flames[[0, 0, 1, 1, 2, 1, 1][(frame-90) % 7]]
        assert word(slot) == expected
        assert word(slot + sym.SPRITE_PIC_PTR) == expected + 6
assert byte(sym.boss_active) and word(slots[23]) == sym.boss_ship

# Reverse midway through frame one. The countdown must survive the turn.
cpu.mem_write(right + sym.SPRITE_VX, pack("<h", -2))
tick()
assert word(right) == sym.thrust_left_1 and byte(right + sym.SPRITE_TIMER) == 1
tick()
assert word(right) == sym.thrust_left_2

for slot in (right, player):
    cpu.mem_write(slot + sym.SPRITE_COLLIDE, b"\x01")
    for bitmap in explosions:
        tick()
        assert word(slot) == bitmap
        cpu.mem_write(slot + sym.SPRITE_COLLIDE, b"\x03")  # repeated overlap
    tick()
    assert byte(slot + sym.SPRITE_COLLIDE) == 6
assert byte(sym.player_respawn_delay) == 40 and byte(sym.lives) == 2

cpu.reg_write(UC_X86_REG_SI, rock)
cpu.mem_write(rock + sym.SPRITE_PENDING, pack("<H", sym.eight))
directions = [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, -1), (-1, 1), (1, 1)]
for i, (dx, dy) in enumerate(directions):
    cpu.mem_write(rock + sym.SPRITE_X, pack("<HH", 100+dx, 100+dy))
    cpu.reg_write(UC_X86_REG_DX, 100)
    call(sym.update_animation, 100)
    assert byte(rock + sym.SPRITE_FACING) == i
    assert word(rock) == (rocks + explosions)[i]
call(sym.set_facing, sym.FACE_FIXED)
call(sym.update_animation, 100)
assert word(rock) == sym.asteroid
# A fresh encounter stays on screen for 536 updates, irrespective of terrain.
def encounter():
    cpu.mem_write(256, data)
    cpu.reg_write(UC_X86_REG_ES, 0x2000)
    cpu.mem_write(0x20000, bytes(16384))
    call(sym.init_sprites)
    call(sym.erase_sprites)
    call(sym.runbook_reset)
    tick()
    assert byte(sym.boss_hp) == 10


boss = slots[sym.BOSS_SLOT_INDEX]
encounter()
for frame in range(1, 537):
    tick(2 if frame % 3 == 0 else 0)
    if frame == 104:
        assert word(boss + sym.SPRITE_Y) == 24
    assert (word(boss + sym.SPRITE_Y) == 168) == (frame == 536)

encounter()
for _ in range(48):
    tick()


def beam(i, x, y):
    cpu.mem_write(sym.laser_active_arr+i, b"\x01")
    cpu.mem_write(sym.laser_x_arr+2*i, pack("<H", x))
    cpu.mem_write(sym.laser_y_arr+2*i, pack("<H", y+sym.LASER_Y_SPEED))


# Miss the right edge and the bottom, then hit with the tip of one beam.
beam(0, 208, 48)
beam(1, 144, 80)
beam(2, 144, 41)
call(sym.advance_laser)
assert byte(sym.boss_hp) == 9 and not byte(sym.laser_active_arr+2)
cpu.mem_write(sym.laser_active_arr, bytes(4))
for expected in [5, 1, 0]:
    for i in range(4):
        beam(i, 160, 60)
    call(sym.advance_laser)
    assert byte(sym.boss_hp) == expected
    assert byte(boss + sym.SPRITE_COLLIDE) == (expected == 0)
    call(sym.advance_laser)
    assert byte(sym.boss_hp) == expected
    if expected:
        tick()
        assert word(boss) == sym.boss_ship and word(sym.score) == 0
# Eight simultaneous explosions run through all four frames, four times.
video = 0x20000
cpu.reg_write(UC_X86_REG_ES, video >> 4)
layouts = set()
for group in range(4):
    for bitmap in explosions:
        call(sym.tick_boss_bursts)
        assert not cpu.reg_read(UC_X86_REG_EFLAGS) & 1
        assert byte(sym.burst_round) == group + 1
        assert all(word(slot) == bitmap for slot in slots[:8])
        positions = frozenset((word(slot+sym.SPRITE_X), word(slot+sym.SPRITE_Y))
                              for slot in slots[:8])
        assert len(positions) == 8
        layouts.add(positions)
        call(sym.draw_sprites)
        call(sym.erase_sprites)
assert len(layouts) == 4
call(sym.tick_boss_bursts)
assert cpu.reg_read(UC_X86_REG_EFLAGS) & 1
assert word(sym.score) == 1000

# Seed and restore with ES pointing at CGA, as it does in the game.
cpu.mem_write(256, data)
call(sym.seed_sprites_list_defaults)
cpu.mem_write(sym.ticks_elapsed, pack("<H", 65530))
# Supply a visible mock BIOS font and test that the level banner disappears.
cpu.mem_write(0xffa6e, bytes([255])*128*8)
call(sym.start_new_game)
assert cpu.mem_read(sym.level_text, 8) == b"LEVEL 1\0"
assert byte(video + 48*80 + 33) != 0
for elapsed in (sym.LEVEL_TICKS-1, sym.LEVEL_TICKS):
    cpu.mem_write(sym.ticks_elapsed, pack("<H", (65530+elapsed) % 65536))
    call(sym.tick_level_card)
    assert byte(sym.level_card_active) == (elapsed < sym.LEVEL_TICKS)
assert byte(video + 48*80 + 33) == 0
cpu.mem_write(sym.score, pack("<H", 1000))
cpu.mem_write(sym.lives, b"\x02")
# This isolated fixture has only the odd-level map. tests/levels.py covers disk swaps.
cpu.mem_write(sym.level_number, pack("<H", 10))
cpu.mem_write(boss + sym.SPRITE_COLLIDE, b"\x00")
call(sym.advance_level)
assert cpu.mem_read(sym.level_text, 9) == b"LEVEL 11\0"
assert word(sym.score) == 1000 and byte(sym.lives) == 2
assert byte(boss + sym.SPRITE_COLLIDE) == 7 and byte(slots[30]+sym.SPRITE_COLLIDE) == 7
assert word(sym.world_y) == 0 and word(sym.next_event) == word(sym.level_events)
assert not byte(sym.boss_active) and not byte(sym.burst_round)
cpu.mem_write(video, bytes(16384))
# Exercise both odd and even byte widths at normal and wrapping CGA addresses.
mines = [sym.mine_0, sym.mine_1, sym.mine_2, sym.mine_3]
fighters = [sym.alien_ship, sym.alien_left, sym.alien_right]
for bitmap in mines + fighters:
    width = 16 if bitmap in fighters else 12
    height = 12
    stride = width // 4
    assert cpu.mem_read(bitmap, 6) == pack("<HHH", width, height, stride)
    for offset in (100, 8190):
        expected = bytearray(16384)
        for row in range(height):
            for col in range(stride):
                addr = (row//(height//2))*8192 + (offset + (row%(height//2))*80 + col) % 8192
                expected[addr] = byte(bitmap + 6 + row*stride + col)
        cpu.mem_write(video + (offset+stride-1) % 8192, b"\x01")
        cpu.mem_write(rock + sym.SPRITE_COLLIDE, b"\x00")
        cpu.reg_write(UC_X86_REG_BX, rock + sym.SPRITE_COLLIDE)
        cpu.reg_write(UC_X86_REG_SI, bitmap + 6)
        for routine in (sym.draw_sprite, sym.clear_sprite):
            cpu.reg_write(UC_X86_REG_DI, offset)
            cpu.reg_write(UC_X86_REG_CX, height)
            cpu.reg_write(UC_X86_REG_DX, stride)
            call(routine)
            assert byte(rock + sym.SPRITE_COLLIDE) == 1
            assert cpu.mem_read(video, 16384) == expected
            expected = bytearray(16384)
print("Animation and boss checks passed")
