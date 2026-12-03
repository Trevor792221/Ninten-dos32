#!/usr/bin/env python3
"""Boot NESOS from every possible MMC1 power-on state.

Real MMC1 chips power up with an unspecified PRG mode and bank, so $C000 may
show any 16 KB bank.  This runs the ROM on py65 with a small MMC1 model
(serial shift register, PRG modes 0-3) and checks that, from every starting
state, the CPU reaches the kernel's idle loop with the mapper configured as
the kernel expects (mode 3, bank 6 at $8000, WRAM enabled).

Every bank ends in the reset stub except bank 0, which is the first half of
NES-Diag's code and can't hold one.  It only comes up at $C000 when the MMC1
powers on in PRG mode 2 with bank 0 selected, so those states are skipped.
Mode 3, the state most MMC1 games rely on, always shows bank 7.
"""
import os
import re
import sys
from py65.devices.mpu6502 import MPU

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROM = os.path.join(ROOT, 'build', 'nesos.nes')
LBL = os.path.join(ROOT, 'build', 'nesos.lbl')
NESOS_BANK = 6


class MMC1Bus:
    def __init__(self, prg, ctrl, bank):
        self.prg = prg
        self.ram = bytearray(0x800)
        self.wram = bytearray(0x2000)
        self.ctrl = ctrl
        self.bank = bank
        self.shift = 0x10
        self.last_write_cycle = None

    def _map(self, addr):
        mode = (self.ctrl >> 2) & 3
        nbanks = len(self.prg) // 0x4000
        if mode in (0, 1):
            base = (self.bank & 0x0E) * 0x4000
            return self.prg[(base + addr - 0x8000) % len(self.prg)]
        if addr < 0xC000:
            b = 0 if mode == 2 else self.bank % nbanks
        else:
            b = self.bank % nbanks if mode == 2 else nbanks - 1
        return self.prg[b * 0x4000 + (addr & 0x3FFF)]

    def __getitem__(self, addr):
        if isinstance(addr, slice):
            return [self[a] for a in range(*addr.indices(0x10000))]
        if addr < 0x2000:
            return self.ram[addr & 0x7FF]
        if addr == 0x2002:
            return 0x80                     # always in vblank
        if addr < 0x6000:
            return 0
        if addr < 0x8000:
            return self.wram[addr - 0x6000]
        return self._map(addr)

    def __setitem__(self, addr, value):
        if isinstance(addr, slice):
            for a, v in zip(range(*addr.indices(0x10000)), value):
                self[a] = v
            return
        if addr < 0x2000:
            self.ram[addr & 0x7FF] = value
        elif 0x6000 <= addr < 0x8000:
            self.wram[addr - 0x6000] = value
        elif addr >= 0x8000:
            if value & 0x80:
                self.shift = 0x10
                self.ctrl |= 0x0C
                return
            done = self.shift & 1
            self.shift = (self.shift >> 1) | ((value & 1) << 4)
            if done:
                reg = (addr >> 13) & 3
                if reg == 0:
                    self.ctrl = self.shift
                elif reg == 3:
                    self.bank = self.shift
                self.shift = 0x10


def main():
    labels = {}
    for line in open(LBL):
        m = re.match(r'al ([0-9A-F]+) \.(\w+)', line)
        if m:
            labels[m.group(2)] = int(m.group(1), 16)
    prg = open(ROM, 'rb').read()[16:]
    failures = skipped = 0
    for ctrl in range(0, 0x20, 4):          # every PRG mode / CHR mode combo
        for bank in range(0, 0x20):
            if (ctrl & 0x0C) == 0x08 and bank % 8 == 0:
                skipped += 1                # NES-Diag's code at $C000
                continue
            bus = MMC1Bus(prg, ctrl, bank)
            mpu = MPU(memory=bus)
            mpu.pc = bus[0xFFFC] | bus[0xFFFD] << 8
            for _ in range(400000):
                if mpu.pc == labels['idle_loop']:
                    break
                mpu.step()
            ok = (mpu.pc == labels['idle_loop'] and (bus.ctrl & 0x0C) == 0x0C
                  and bus.bank & 0x0F == NESOS_BANK and not bus.bank & 0x10)
            if not ok:
                failures += 1
                print('FAIL ctrl=%02X bank=%02X pc=%04X' % (ctrl, bank, mpu.pc))
    print('MMC1 power-on states: %d tested, %d failed, %d skipped'
          % (8 * 32 - skipped, failures, skipped))
    sys.exit(1 if failures else 0)


if __name__ == '__main__':
    main()
