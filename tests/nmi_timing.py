#!/usr/bin/env python3
"""Cycle-count the NMI handler's vblank-critical section with py65.

On real hardware every PPU write must land inside vblank: 20 scanlines =
2273 CPU cycles on NTSC (PAL is much longer).  Emulators are forgiving here,
so this checks the worst cases explicitly:
  * 3 nametable rows queued (the planner's maximum), no palette
  * 1 row queued together with a full palette upload
"""
import os
import re
import sys
from py65.devices.mpu6502 import MPU

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROM = os.path.join(ROOT, 'build', 'nesos.nes')
LBL = os.path.join(ROOT, 'build', 'nesos.lbl')

NTSC_VBLANK = 2273
NMI_ENTRY = 7            # interrupt sequence
WORST_LATENCY = 7        # longest instruction that may be executing
OAM_DMA = 514

def labels():
    out = {}
    for line in open(LBL):
        m = re.match(r'al ([0-9A-F]+) \.(\w+)', line)
        if m:
            out[m.group(2)] = int(m.group(1), 16)
    return out

def measure(plan_cnt, pal_now):
    lab = labels()
    rom = open(ROM, 'rb').read()[16:]
    mpu = MPU()
    mem = mpu.memory
    mem[0x8000:0x10000] = list(rom[-0x8000:])   # NESOS: banks 6-7
    # zero page per src/nesos.inc
    mem[0x1D] = pal_now
    mem[0x1E] = plan_cnt
    for i in range(3):
        mem[lab['plan_ppuhi'] + i] = 0x20 + i
        mem[lab['plan_ppulo'] + i] = 0x60
        mem[lab['plan_ptrhi'] + i] = 0x60 + i
    mpu.sp = 0xF0
    mpu.pc = lab['nmi']
    target = lab['read_input']
    start = mpu.processorCycles
    for _ in range(5000):
        op = mem[mpu.pc]
        if op == 0x20 and mem[mpu.pc + 1] | (mem[mpu.pc + 2] << 8) == target:
            break
        mpu.step()
    else:
        raise RuntimeError('did not reach end of vblank section')
    return mpu.processorCycles - start + NMI_ENTRY + WORST_LATENCY + OAM_DMA

def main():
    ok = True
    for rows, pal in ((3, 0), (1, 1), (0, 0)):
        c = measure(rows, pal)
        status = 'OK' if c < NTSC_VBLANK else 'OVER BUDGET'
        ok &= c < NTSC_VBLANK
        print('rows=%d palette=%d: %4d / %d cycles  %s' % (rows, pal, c, NTSC_VBLANK, status))
    sys.exit(0 if ok else 1)

if __name__ == '__main__':
    main()
