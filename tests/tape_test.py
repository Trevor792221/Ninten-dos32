#!/usr/bin/env python3
"""Check the Famicom Data Recorder driver (src/tape.s) end to end.

The bus follows the hardware (nesdev wiki, "Family BASIC Data Recorder"):
$4016 bit 0 drives the recorder, and the recorder comes back on $4016 bit 1,
but only while $4016 bit 2 is set.

Runs tape_write on py65 and records every change of $4016 bit 0 with its
CPU cycle, which gives the waveform that would go onto the tape.  Then the
waveform is played back while tape_read_header and tape_read_data run, the
way a recorder would play it: with silence first, at a different speed,
inverted, with one half of each cycle stretched, with every edge smeared
by the playback filter, with jitter, or damaged.
"""
import os
import random
import re
import sys
from bisect import bisect_right
from py65.devices.mpu6502 import MPU

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mmc1_boot import MMC1Bus, ROM, LBL  # noqa: E402

FILEBUF, FSIZE = 0x0400, 0x4B
STOP = 0x0300                   # return address that ends a call
CPU_HZ = 1789773


def labels():
    out = {}
    for line in open(LBL):
        m = re.match(r'al ([0-9A-F]+) \.(\w+)', line)
        if m:
            out[m.group(2)] = int(m.group(1), 16)
    return out


class TapeBus(MMC1Bus):
    def __init__(self, prg):
        super().__init__(prg, 0x0C, 0)
        self.mpu = None
        self.recording = False
        self.out = [(0, 0)]       # (cycle, level) of $4016 bit 0
        self.play = None          # (edge cycles, first level) for $4016 bit 1
        self.cancel_at = None     # cycle after which B reads as pressed
        self.reads = 0            # $4016 reads since the last write
        self.last = 0             # last value written to $4016

    def __getitem__(self, addr):
        if addr == 0x4016:
            self.reads += 1
            v = 0
            if self.play and self.last & 0x04:          # readback enabled
                edges, first = self.play
                level = first ^ (bisect_right(edges, self.mpu.processorCycles) & 1)
                v |= level << 1
            if (self.cancel_at is not None and self.reads == 2
                    and self.mpu.processorCycles > self.cancel_at):
                v |= 1                                  # B on controller 1
            return v
        if addr == 0x4017:
            return 0
        return super().__getitem__(addr)

    def __setitem__(self, addr, value):
        if addr == 0x4016:
            self.reads = 0
            self.last = value
            level = value & 1
            if self.recording and level != self.out[-1][1]:
                self.out.append((self.mpu.processorCycles, level))
            return
        super().__setitem__(addr, value)


def call(bus, mpu, addr, limit=60_000_000):
    mpu.sp = 0xFF
    mpu.memory[0x1FF] = (STOP - 1) >> 8
    mpu.memory[0x1FE] = (STOP - 1) & 0xFF
    mpu.sp = 0xFD
    mpu.pc = addr
    start = mpu.processorCycles
    while mpu.pc != STOP:
        mpu.step()
        assert mpu.processorCycles - start < limit, 'runaway at %04X' % mpu.pc


def machine(prg):
    bus = TapeBus(prg)
    mpu = MPU(memory=bus)
    bus.mpu = mpu
    return bus, mpu


def record(prg, lbl, name, data):
    bus, mpu = machine(prg)
    wb = lbl['wordbuf']
    for i in range(9):
        bus[wb + i] = (name.encode() + bytes(9))[i]
    for i, b in enumerate(data):
        bus[FILEBUF + i] = b
    bus[FSIZE], bus[FSIZE + 1] = len(data) & 0xFF, len(data) >> 8
    bus.recording = True
    call(bus, mpu, lbl['tape_write'])
    assert len(bus.out) > 1000, 'nothing reached the recorder on $4016 bit 0'
    t0 = bus.out[1][0]
    return [c - t0 for c, _ in bus.out[1:]], mpu.processorCycles - t0


def play(prg, lbl, edges, speed=1.0, invert=False, silence=20000):
    """Return a fresh machine whose $4016 bit 1 plays the recorded edges."""
    bus, mpu = machine(prg)
    bus.play = ([silence + int(e / speed) for e in edges], 1 if invert else 0)
    return bus, mpu


def read_file(bus, mpu, lbl):
    call(bus, mpu, lbl['tape_read_header'])
    if mpu.p & 1:
        return 'cancel', None, None
    thdr = lbl.get('thdr', 0xE0)
    name = bytes(bus[thdr + 2 + i] for i in range(8)).rstrip(b'\0').decode()
    call(bus, mpu, lbl['tape_read_data'])
    if mpu.p & 1:
        return {1: 'cancel', 2: 'error', 3: 'checksum'}[mpu.a], name, None
    n = bus[FSIZE] | bus[FSIZE + 1] << 8
    return 'ok', name, bytes(bus[FILEBUF + i] for i in range(n))


def main():
    lbl = labels()
    prg = open(ROM, 'rb').read()[16:]
    rnd = random.Random(7)
    data = bytes(rnd.randrange(256) for _ in range(200))
    edges, length = record(prg, lbl, 'hello', data)
    print('block: %d edges, %.2f s' % (len(edges), length / CPU_HZ))
    failures = []

    def check(what, got, want):
        ok = got == want
        print('%-34s %s' % (what, 'ok' if ok else 'FAIL %r' % (got,)))
        if not ok:
            failures.append(what)

    for speed in (1.0, 0.88, 1.12):
        for invert in (False, True):
            bus, mpu = play(prg, lbl, edges, speed, invert)
            st, name, got = read_file(bus, mpu, lbl)
            check('speed %.2f%s' % (speed, ' inverted' if invert else ''),
                  (st, name, got == data), ('ok', 'hello', True))

    # an uneven duty cycle: every other edge late, so one half of each
    # cycle is longer than the other
    for d in (130, 220):
        skew = [e + (d if i % 2 else 0) for i, e in enumerate(edges)]
        for speed in (0.88, 1.12):
            st, name, got = read_file(*play(prg, lbl, skew, speed), lbl)
            check('uneven duty %d, speed %.2f' % (d, speed), (st, got == data), ('ok', True))

    # the playback filter smears the edges: each one lands half way between
    # two of the originals, so halves next to a change of bit blend together
    smear = [(a + b) // 2 for a, b in zip(edges, edges[1:])]
    for speed in (1.0, 0.9, 1.1):
        for invert in (False, True):
            st, name, got = read_file(*play(prg, lbl, smear, speed, invert), lbl)
            check('smeared edges, speed %.2f%s' % (speed, ' inverted' if invert else ''),
                  (st, got == data), ('ok', True))

    # jitter: every edge a random -60..+60 cycles off, on top of a skew
    jit = [e + rnd.randint(-60, 60) + (100 if i % 2 else 0) for i, e in enumerate(smear)]
    st, name, got = read_file(*play(prg, lbl, jit, 0.95), lbl)
    check('jitter on smeared, skewed edges', (st, got == data), ('ok', True))

    # calibration: on an exact leader (56 counts a cycle) the thresholds
    # must come out where tape_scale means them to be.  This keeps T_KS and
    # T_KD in src/tape.s honest if the read loops change.
    halves = [448] * 400 + [3 * 448] * 2 + [448] * 2 + [448] * 64
    cal = [0]
    for h in halves:
        cal.append(cal[-1] + h)
    bus, mpu = play(prg, lbl, cal, silence=5000)
    call(bus, mpu, lbl['tape_sync'])
    tbit, tsync = bus[lbl.get('tbit', 0xFE)], bus[0xED]
    ks, kd = 10, 4
    check('calibration: bit threshold', abs(tbit - (84 - kd)) <= 1, True)
    check('calibration: sync threshold', abs(tsync - (126 - ks)) <= 2, True)

    # 1 KB, the largest file, and an empty one
    big = bytes(rnd.randrange(256) for _ in range(1024))
    e2, _ = record(prg, lbl, 'big', big)
    st, name, got = read_file(*play(prg, lbl, e2), lbl)
    check('1024-byte file', (st, name, got == big), ('ok', 'big', True))
    e3, _ = record(prg, lbl, 'empty', b'')
    check('empty file', read_file(*play(prg, lbl, e3), lbl), ('ok', 'empty', b''))

    # two blocks back to back: both are found in order
    e4, l4 = record(prg, lbl, 'second', b'2nd')
    gap = length + 30000
    both = edges + [gap + e for e in e4]
    bus, mpu = play(prg, lbl, both)
    check('first of two blocks', read_file(bus, mpu, lbl)[:2], ('ok', 'hello'))
    check('second of two blocks', read_file(bus, mpu, lbl), ('ok', 'second', b'2nd'))

    # a dropout in the data: one bit cycle lost.  The data is the last
    # 16 * (200 + 2) edges before the 100-zero trailer.
    damaged = list(edges)
    k = len(damaged) - 200 - 16 * 100
    del damaged[k:k + 2]
    check('damaged data', read_file(*play(prg, lbl, damaged), lbl)[0], 'checksum')

    # the tape stops part way through
    check('tape stops', read_file(*play(prg, lbl, edges[:len(edges) * 3 // 4]), lbl)[0],
          'error')

    # nothing on the tape: B cancels the search
    bus, mpu = machine(prg)
    bus.cancel_at = 200000
    check('B cancels the search', read_file(bus, mpu, lbl)[0], 'cancel')

    print('tape: %d failed' % len(failures), failures or '')
    sys.exit(1 if failures else 0)


if __name__ == '__main__':
    main()
