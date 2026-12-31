"""Exercise the COM routines with an in-memory DOS file and BIOS keyboard."""
from pathlib import Path
from struct import pack, unpack
from subprocess import run
from tempfile import TemporaryDirectory
from types import SimpleNamespace

from unicorn import Uc, UC_ARCH_X86, UC_MODE_16, UC_HOOK_INTR, UC_HOOK_CODE
from unicorn.x86_const import (
    UC_X86_REG_AX, UC_X86_REG_CX, UC_X86_REG_DX, UC_X86_REG_EFLAGS,
    UC_X86_REG_ES, UC_X86_REG_IP, UC_X86_REG_SP,
)

names = """load_high_scores exit_to_dos exit_to_dos.wait_game_over
ticks_elapsed LEVEL_TICKS score hi_table hi_error hi_row write_string""".split()
with TemporaryDirectory() as temp:
    asm = Path(temp) / "high.asm"
    com = asm.with_suffix(".com")
    asm.write_text('cpu 8086\n%include "megafast.asm"\ndw ' + ",".join(names) + "\n")
    run(["nasm", "-f", "bin", str(asm), "-o", str(com)],
        cwd=Path(__file__).resolve().parents[1], check=True)
    data = com.read_bytes()

symbols = unpack("<" + "H"*len(names), data[-2*len(names):])
sym = SimpleNamespace(**dict(zip([n.split(".")[-1] for n in names], symbols)))
empty = [(b"___", 0)] * 10


def encode(rows):
    return b"".join(pack("<3sH", name, points) for name, points in rows)


def game(file, points, keys, expected, read_only=False):
    cpu = Uc(UC_ARCH_X86, UC_MODE_16)
    cpu.mem_map(0, 0x100000)
    cpu.mem_write(256, data)
    cpu.reg_write(UC_X86_REG_ES, 0x2000)
    inputs = iter(keys + " ")
    displayed = []
    elapsed = 0

    def interrupt(cpu, number, _):
        nonlocal file
        ax = cpu.reg_read(UC_X86_REG_AX)
        if number == 0x16:
            assert elapsed == 2*sym.LEVEL_TICKS
            cpu.reg_write(UC_X86_REG_AX, ord(next(inputs)))
            return
        if number == 0x10:
            assert ax == 3
            return
        assert number == 0x21
        addr = cpu.reg_read(UC_X86_REG_DX)
        count = cpu.reg_read(UC_X86_REG_CX)
        flags = cpu.reg_read(UC_X86_REG_EFLAGS) & ~1
        op = ax >> 8
        if op in (0x3c, 0x3d):
            assert cpu.mem_read(addr, 12) == b"MEGAFAST.HI\0"
            if op == 0x3c:
                assert file is None
                file = b""
            if file is None:
                ax, flags = 2, flags | 1
            elif read_only and ax == 0x3d01:
                ax, flags = 5, flags | 1
            else:
                ax = 5
        elif op == 0x3f:
            cpu.mem_write(addr, file[:count])
            ax = len(file[:count])
        elif op == 0x40:
            file = bytes(cpu.mem_read(addr, count))
            ax = count
        else:
            assert op in (0x25, 0x3e)
        cpu.reg_write(UC_X86_REG_AX, ax)
        cpu.reg_write(UC_X86_REG_EFLAGS, flags)

    def timer(cpu, addr, size, _):
        nonlocal elapsed
        elapsed += 1
        cpu.mem_write(sym.ticks_elapsed, pack("<H", (65530+elapsed) & 65535))

    def text(cpu, addr, size, _):
        ptr, = unpack("<H", cpu.mem_read(cpu.reg_read(UC_X86_REG_SP)+2, 2))
        if ptr == sym.hi_row:
            displayed.append(bytes(cpu.mem_read(ptr, 16)))

    cpu.hook_add(UC_HOOK_INTR, interrupt)
    for addr, hook in [(sym.wait_game_over, timer), (sym.write_string, text)]:
        cpu.hook_add(UC_HOOK_CODE, hook, begin=addr, end=addr)
    for entry in (sym.load_high_scores, sym.exit_to_dos):
        cpu.mem_write(sym.score, pack("<H", points))
        cpu.mem_write(sym.ticks_elapsed, pack("<H", 65530))
        cpu.reg_write(UC_X86_REG_SP, 0xff00)
        cpu.mem_write(0xff00, pack("<H", 0xfff0))
        cpu.emu_start(entry, 0xfff0, count=500000)
        assert cpu.reg_read(UC_X86_REG_IP) == 0xfff0
    assert next(inputs, None) is None
    assert displayed == [b"%2d   %s   %5d" % (i, name, value)
                         for i, (name, value) in enumerate(expected, 1)]
    return file


initial = game(None, 0, "", empty)
assert initial == encode(empty)
rows = [(b"ABC", 1234)] + empty[1:]
saved = game(initial, 1234, "a1\rbz\x08c\r", rows)
assert saved == encode(rows)
full = [(b"AAA", i*100) for i in range(10, 0, -1)]
assert game(encode(full), 100, "", full) == encode(full)
tied = full[:6] + [(b"XYZ", 500)] + full[6:9]
assert game(encode(full), 500, "xyz\r", tied) == encode(tied)
best = [(b"MAX", 65535)] + full[:9]
assert game(encode(full), 65535, "MAX\r", best) == encode(best)
assert game(encode(full), 65535, "MAX\r", best, read_only=True) == encode(full)
assert game(b"short", 0, "", empty) == b"short"
print("High score checks passed")
