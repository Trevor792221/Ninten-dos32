#!/usr/bin/env python3
"""Check the boot self test (src/post.s) by injecting hardware faults.

Runs the ROM on py65 with a small console model: internal RAM, cartridge
WRAM, the MMC1 and just enough PPU to capture what is written to the
nametable.  A healthy console must reach the kernel's idle loop.  Each faulty
one (bad internal RAM, aliased RAM, missing or bad WRAM, a CPU with a broken
ADC) must stop in post_stop with the right message on screen, and the WRAM
test must leave the battery-backed contents as they were.
"""
import os
import random
import re
import sys
from py65.devices.mpu6502 import MPU

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mmc1_boot import MMC1Bus, ROM, LBL  # noqa: E402


class Console(MMC1Bus):
    """MMC1Bus plus a PPU that records nametable writes, and fault hooks."""

    def __init__(self, prg, ram_fault=None, wram_fault=None, ram_addr=None):
        super().__init__(prg, 0x0C, 0)
        self.vram = bytearray(0x4000)
        self.vaddr = 0
        self.latch = 0
        self.ram_fault = ram_fault        # (addr, stuck bit mask)
        self.wram_fault = wram_fault      # 'absent' or (addr, stuck bit mask)
        self.ram_addr = ram_addr or (lambda a: a & 0x7FF)

    def __getitem__(self, addr):
        if isinstance(addr, slice):
            return super().__getitem__(addr)
        if addr < 0x2000:
            a = self.ram_addr(addr)
            v = self.ram[a]
            if self.ram_fault and a == self.ram_fault[0]:
                v |= self.ram_fault[1]
            return v
        if addr == 0x2002:
            self.latch = 0
            return 0x80
        if 0x6000 <= addr < 0x8000:
            if self.wram_fault == 'absent':
                return addr >> 8                # open bus
            v = self.wram[addr - 0x6000]
            if self.wram_fault and addr == self.wram_fault[0]:
                v |= self.wram_fault[1]
            return v
        return super().__getitem__(addr)

    def __setitem__(self, addr, value):
        if isinstance(addr, slice):
            return super().__setitem__(addr, value)
        if addr < 0x2000:
            self.ram[self.ram_addr(addr)] = value
        elif addr == 0x2006:
            if self.latch == 0:
                self.vaddr = (value & 0x3F) << 8 | (self.vaddr & 0xFF)
            else:
                self.vaddr = (self.vaddr & 0xFF00) | value
            self.latch ^= 1
        elif addr == 0x2007:
            self.vram[self.vaddr & 0x3FFF] = value
            self.vaddr += 1
        elif 0x6000 <= addr < 0x8000 and self.wram_fault == 'absent':
            pass
        else:
            super().__setitem__(addr, value)

    def text(self):
        rows = []
        for r in range(30):
            b = self.vram[0x2000 + r * 32: 0x2000 + r * 32 + 32]
            rows.append(bytes(c if 32 <= c < 127 else 32 for c in b).decode().strip())
        return [r for r in rows if r]


def labels():
    out = {}
    for line in open(LBL):
        m = re.match(r'al ([0-9A-F]+) \.(\w+)', line)
        if m:
            out[m.group(2)] = int(m.group(1), 16)
    return out


def boot(bus, lbl, broken_adc=False):
    mpu = MPU(memory=bus)
    if broken_adc:
        good = MPU.instruct[0x69]

        def adc_without_overflow(cpu):
            good(cpu)
            cpu.p &= ~cpu.OVERFLOW
        mpu.instruct = list(MPU.instruct)
        mpu.instruct[0x69] = adc_without_overflow
    mpu.pc = bus[0xFFFC] | bus[0xFFFD] << 8
    for _ in range(1000000):
        if mpu.pc in (lbl['idle_loop'], lbl['post_stop']):
            break
        mpu.step()
    return 'ok' if mpu.pc == lbl['idle_loop'] else \
        'halt' if mpu.pc == lbl['post_stop'] else 'hang %04X' % mpu.pc


def main():
    lbl = labels()
    prg = open(ROM, 'rb').read()[16:]
    failures = []

    def expect(name, bus, want, message=None, **kw):
        got = boot(bus, lbl, **kw)
        screen = bus.text()
        ok = got == want and (message is None or message in screen)
        print('%-28s %-5s %s' % (name, got, ' | '.join(screen) if got == 'halt' else ''))
        if not ok:
            failures.append(name)
        return bus

    bus = expect('healthy console', Console(prg), 'ok')
    if bus[0x3D] != 1:          # py65 implements decimal mode
        failures.append('cpu id')

    expect('stuck bit at $0345', Console(prg, ram_fault=(0x345, 0x04)), 'halt',
           'internal RAM error at $0300')
    expect('stuck bit at $0000', Console(prg, ram_fault=(0x000, 0x80)), 'halt',
           'internal RAM error at $0000')
    # A10 stuck low: $0400-$07FF alias $0000-$03FF, which a byte-by-byte
    # pattern test can't see.
    expect('address line A10 dead', Console(prg, ram_addr=lambda a: a & 0x3FF),
           'halt', 'internal RAM error at $0000')
    expect('no WRAM', Console(prg, wram_fault='absent'), 'halt',
           'cartridge WRAM error at $6000')

    bus = Console(prg, wram_fault=(0x7123, 0x10))
    rnd = random.Random(1)
    saved = bytes(rnd.randrange(256) for _ in range(0x2000))
    bus.wram[:] = saved
    expect('stuck bit at $7123', bus, 'halt', 'cartridge WRAM error at $7100')
    if bytes(bus.wram) != saved:
        print('WRAM contents were changed by the test')
        failures.append('wram preserved')

    expect('ADC never sets V', Console(prg), 'halt', 'CPU error in test 02',
           broken_adc=True)

    print('self test: %d failed' % len(failures), failures or '')
    sys.exit(1 if failures else 0)


if __name__ == '__main__':
    main()
