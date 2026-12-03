#!/usr/bin/env python3
"""Make a WAV of a file as Ninten-dos 32's "tsave" would put it on tape.

    python3 tools/tapewav.py FILE NAME OUT.wav [ROM]

Record OUT.wav onto a cassette (or play it into the Data Recorder's input),
then on the console: tload NAME.  This is how to put a program (an .nxe
file) onto the disk without a nesp32.

The waveform is not worked out here: the ROM's own tape_write (src/tape.s)
runs on py65, as in tests/tape_test.py, and every change of $4016 bit 0 is
an edge.  ROM defaults to build/nesos.nes, with its labels beside it.
Needs py65 (pip install py65).
"""
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'tests'))

RATE = 44100
CPU_HZ = 1789773            # NTSC; the reader times the tape, not the CPU


def main(argv):
    if len(argv) < 4:
        print(__doc__)
        return 1
    path, name, out = argv[1], argv[2], argv[3]
    import tape_test                    # the test's model of the bus
    if len(argv) > 4:
        tape_test.ROM = argv[4]
        tape_test.LBL = os.path.splitext(argv[4])[0] + '.lbl'
    data = open(path, 'rb').read()
    if len(data) > 1024:
        raise SystemExit('%s: %d bytes; a file is 1024 at most' % (path, len(data)))
    if not 1 <= len(name) <= 8:
        raise SystemExit('the name is 1 to 8 characters')
    prg = open(tape_test.ROM, 'rb').read()[16:]
    lbl = tape_test.labels()
    edges, total = tape_test.record(prg, lbl, name, data)
    lead = RATE // 2                    # half a second of silence each end
    n = lead * 2 + int(total * RATE / CPU_HZ) + 1
    samples = bytearray([128]) * n
    level, i = 0, 0
    for k in range(lead, n - lead):
        t = (k - lead) * CPU_HZ / RATE
        while i < len(edges) and edges[i] <= t:
            level ^= 1
            i += 1
        samples[k] = 200 if level else 56
    with open(out, 'wb') as f:
        f.write(b'RIFF' + struct.pack('<I', 36 + n) + b'WAVE')
        f.write(b'fmt ' + struct.pack('<IHHIIHH', 16, 1, 1, RATE, RATE, 1, 8))
        f.write(b'data' + struct.pack('<I', n) + bytes(samples))
    print('%s: %d bytes as "%s", %.1f seconds' % (out, len(data), name, n / RATE))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
