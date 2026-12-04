#!/usr/bin/env python3
"""The RAM found at power-on (src/memsize.s), on py65 with MMC1.

Internal RAM of 2 KB (stock, repeated four times), 4 KB and 8 KB (expanded);
cartridge RAM of 8 KB and of 2 KB repeated; a bad byte in the expansion;
and that the cartridge RAM's contents (the disk) survive the probes.
"""
import os
import re
import sys
import unittest

from py65.devices.mpu6502 import MPU

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mmc1_boot import MMC1Bus, ROM, LBL, NESOS_BANK  # noqa: E402

RAM_KB, WRAM_KB = 0x03FE, 0x03FF


def labels():
    lab = {}
    for line in open(LBL):
        m = re.match(r'al ([0-9A-F]+) \.(\w+)', line)
        if m:
            lab[m.group(2)] = int(m.group(1), 16)
    return lab


class Bus(MMC1Bus):
    """MMC1Bus with internal RAM of ram bytes and cartridge RAM of wram,
    each repeated to fill its range; stuck: an address that reads $00."""

    def __init__(self, prg, ram=0x800, wram=0x2000, stuck=None):
        super().__init__(prg, 0x0C, NESOS_BANK)
        self.ram = bytearray(ram)
        self.wram = bytearray(wram)
        self.stuck = stuck

    def __getitem__(self, addr):
        if isinstance(addr, slice):
            return [self[a] for a in range(*addr.indices(0x10000))]
        if addr < 0x2000:
            if addr == self.stuck:
                return 0
            return self.ram[addr % len(self.ram)]
        if 0x6000 <= addr < 0x8000:
            return self.wram[(addr - 0x6000) % len(self.wram)]
        return super().__getitem__(addr)

    def __setitem__(self, addr, value):
        if isinstance(addr, slice):
            return super().__setitem__(addr, value)
        if addr < 0x2000:
            self.ram[addr % len(self.ram)] = value
        elif 0x6000 <= addr < 0x8000:
            self.wram[(addr - 0x6000) % len(self.wram)] = value
        else:
            super().__setitem__(addr, value)


class PowerOn(unittest.TestCase):
    lab = labels()
    prg = open(ROM, 'rb').read()[16:]

    def boot(self, **kw):
        bus = Bus(self.prg, **kw)
        for i in range(len(bus.wram)):                  # a disk's worth of data
            bus.wram[i] = (i * 7 + 3) & 0xFF
        before = bytes(bus.wram)
        mpu = MPU(memory=bus)
        mpu.pc = bus[0xFFFC] | bus[0xFFFD] << 8
        stop = (self.lab['post_halt'], self.lab['idle_loop'])
        for _ in range(4_000_000):
            if mpu.pc in stop:
                break
            mpu.step()
        return bus, mpu, before

    def found(self, **kw):
        bus, mpu, before = self.boot(**kw)
        self.assertEqual(mpu.pc, self.lab['idle_loop'], 'halted, Y=%02X' % mpu.y)
        return bus[RAM_KB], bus[WRAM_KB], before

    def test_stock(self):
        self.assertEqual(self.found()[:2], (2, 8))

    def test_8k_internal(self):
        self.assertEqual(self.found(ram=0x2000)[:2], (8, 8))

    def test_4k_internal(self):
        self.assertEqual(self.found(ram=0x1000)[:2], (4, 8))

    def test_disk_survives(self):
        # cartridge RAM as it was once the self test is over (post_cpu next)
        bus = Bus(self.prg)
        for i in range(len(bus.wram)):
            bus.wram[i] = (i * 7 + 3) & 0xFF
        before = bytes(bus.wram)
        mpu = MPU(memory=bus)
        mpu.pc = bus[0xFFFC] | bus[0xFFFD] << 8
        for _ in range(4_000_000):
            if mpu.pc == self.lab['post_cpu']:
                break
            mpu.step()
        self.assertEqual(mpu.pc, self.lab['post_cpu'])
        self.assertEqual(bytes(bus.wram), before)

    def test_2k_cartridge_ram_halts(self):
        bus, mpu, _ = self.boot(wram=0x800)
        self.assertEqual(mpu.pc, self.lab['post_halt'])
        self.assertEqual(mpu.y, 0x68)                   # error at $6800

    def test_bad_byte_in_the_expansion(self):
        bus, mpu, _ = self.boot(ram=0x2000, stuck=0x1234)
        self.assertEqual(mpu.pc, self.lab['post_halt'])
        self.assertEqual(mpu.y, 0x12)                   # error at $1200

    def test_aliased_byte_in_the_expansion(self):
        # $1A00-$1AFF wired to $1900-$19FF: only the own-value pass sees it
        lab = self.lab
        bus = Bus(self.prg, ram=0x2000)
        real_get, real_set = bus.__getitem__, bus.__setitem__

        def fold(a):
            return a - 0x100 if 0x1A00 <= a < 0x1B00 else a
        bus.__class__ = type('Aliased', (Bus,), {
            '__getitem__': lambda s, a: real_get(fold(a)) if isinstance(a, int) else real_get(a),
            '__setitem__': lambda s, a, v: real_set(fold(a), v) if isinstance(a, int) else real_set(a, v)})
        mpu = MPU(memory=bus)
        mpu.pc = bus[0xFFFC] | bus[0xFFFD] << 8
        for _ in range(4_000_000):
            if mpu.pc in (lab['post_halt'], lab['idle_loop']):
                break
            mpu.step()
        self.assertEqual(mpu.pc, lab['post_halt'])
        self.assertIn(mpu.y, (0x19, 0x1A))


if __name__ == '__main__':
    unittest.main(verbosity=2)
