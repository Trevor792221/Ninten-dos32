#!/usr/bin/env python3
"""Write build/link.inc: the cycle-timed serial routines for the nesp32 link.

    python3 tools/gen_link.py build/link.inc

Ninten-dos 32 talks to a nesp32 (https://github.com/Armitage64/nesp32) on
controller port 2. Its exchanges are made inside the NMI, so it uses the
"counting" receiver, which has a timeout of its own (nesp32's
gen_link.py --timeout). This is a small rewrite of that generator for the
one case Ninten-dos needs, at the link's rate of 21 CPU cycles a bit, with
the same timing arithmetic; the asserts below check every figure it
depends on. It writes:

    nesp_rx_frame       receive one reply into nesp_rx (carry set: timed out)
    nesp_rx_bytes       nesp_rx_frame past its set-up (unused here)
    nesp_tx_byte        send A as 8N1 on OUT0
    nesp_crc_nib_hi/lo    CRC-16/CCITT-FALSE a nibble at a time (32 bytes)

Everything goes in segment RXTX (fixed bank, page aligned), the CRC's
tables included, so the NMI never depends on which bank is at $8000.

The method and the timing are nesp32's (GPL-3.0, Armitage64/nesp32,
nes/lib/gen_link.py); see src/nesp/LICENSE.
"""

import sys

PERIOD = 21             # CPU cycles a bit (NESP_PERIOD): 85227 baud on NTSC
TO_NES_BITS = 11        # the nesp32 sends 8N2
CRC_POLY = 0x1021
READ_AT = 3             # lda/bit abs read the port on their 4th cycle

# Ways to pass time, (cycles, bytes, lines). None of them touch carry.
PADS = ((2, 1, ["    nop"]), (3, 2, ["    bit $00"]), (7, 2, ["    pha", "    pla"]))


def delay(cycles, use_y=True):
    """Code taking exactly `cycles` cycles, in the fewest bytes."""
    memo = {0: (0, [])}

    def pad(n):
        if n not in memo:
            best = None
            for cost, size, lines in PADS:
                if n - cost >= 0 and n - cost != 1:
                    rest = pad(n - cost)
                    if rest is not None and (best is None or size + rest[0] < best[0]):
                        best = (size + rest[0], lines + rest[1])
            loops, rest = divmod(n - 1, 5)        # ldy #k / dey / bne: 5k + 1
            if rest == 1:
                loops, rest = loops - 1, 6
            if use_y and n >= 12 and 1 <= loops <= 255:
                tail = pad(rest)
                if tail is not None and (best is None or 5 + tail[0] < best[0]):
                    best = (5 + tail[0], ["    ldy #%d" % loops, ":   dey", "    bne :-"] + tail[1])
            memo[n] = best
        return memo[n]

    if cycles < 0 or cycles == 1:
        raise ValueError("cannot pad %d cycles" % cycles)
    found = pad(cycles)
    assert found is not None
    lines = found[1]
    assert count(lines) == cycles, (cycles, lines)
    return lines


def count(lines):
    """Cycles of a run of padding (checks delay())."""
    total, i = 0, 0
    while i < len(lines):
        op = lines[i].split()[0]
        if op == "nop":
            total += 2
        elif op == "bit":
            total += 3
        elif op in ("pha",):
            total += 3
        elif op == "pla":
            total += 4
        elif op == "ldy":
            k = int(lines[i].split("#")[1])
            total += 2 + 5 * k - 1
            i += 2                               # dey / bne
        i += 1
    return total


# The counting receiver (nesp32's timeout_receiver).
LOOK = 6                # bit abs, bne
COUNTED = LOOK + 5      # the look after dex / bne
CLOSE = 3               # close looks after each counted one
WINDOW = 6              # looks where a frame's next byte is due
LOOK_TO_CODE = 4
BIT_LOOP = 16           # lda abs, lsr, ror zp, dex, bne
TAIL = 1 + 2 + 5 + 2 + 2 + 3 + 2 + 5 + 2 + 3 + 3 + 2 + READ_AT
HEADER_TAIL = TAIL - 3 + 2 + 2 + 2 + 4 + 2 + 2 + 3


def receiver():
    pad = PERIOD - BIT_LOOP
    first = int(1.5 * PERIOD - LOOK / 2 - LOOK_TO_CODE - 2 - pad - READ_AT + 0.5)
    skip = 2
    assert pad >= 2 and pad != 3 and first - skip >= 2
    edge = 0.5 * PERIOD + (TO_NES_BITS - 9) * PERIOD
    slack = COUNTED / 2 + 4
    assert TAIL <= edge - slack, "window opens late"
    assert TAIL + (WINDOW - 1) * LOOK >= edge + slack, "window closes early"
    assert HEADER_TAIL <= edge + PERIOD - slack, "look after the header is late"
    lines = ["", ".align 256",
             "; Receive a reply into nesp_rx, %d cycles a bit. nesp_tries is how long" % PERIOD,
             "; to wait for a start bit, in passes of 256 counts of %d cycles."
             % (COUNTED + CLOSE * LOOK),
             "; Carry clear if a frame came, set if the wait ran out. Destroys A, X, Y.",
             ".proc nesp_rx_frame", "    lda #NESP_HEADER", "    ldy #0",
             "    sta nesp_rx_end", "    lda #1", "    ldx #0",
             "@hunt:", "    bit JOY2", "    bne @first"]
    for _ in range(CLOSE):
        lines += ["    bit JOY2", "    bne @byte"]
    lines += ["    dex", "    bne @hunt", "    dec nesp_tries", "    bne @hunt",
              "    sec", "    rts", "@byte:"]
    lines += delay(skip, use_y=False)
    lines += ["@first:"]
    lines += delay(first - skip, use_y=False)
    lines += ["    ldx #8", "@bit:"]
    lines += delay(pad, use_y=False)
    lines += ["    lda JOY2", "    lsr a", "    ror nesp_rx_data", "    dex", "    bne @bit",
              "    lda nesp_rx_data", "    eor #$FF            ; the port inverts D0",
              "    sta a:nesp_rx,y", "    iny", "    cpy nesp_rx_end", "    bne @next",
              "    cpy #NESP_HEADER", "    bne @done",
              "    lda a:nesp_rx + NESP_HEADER - 1     ; the payload's length",
              "    and #NESP_RX_MASK",
              "    adc #NESP_OVERHEAD - 1  ; plus the carry the compare left",
              "    sta nesp_rx_end",
              "@next:", "    lda #1"]
    for _ in range(WINDOW):
        lines += ["    bit JOY2", "    bne @byte"]
    lines += ["    ldx #0", "    jmp @hunt", "@done:", "    clc", "    rts", ".endproc",
              one_page("nesp_rx_frame"), "nesp_rx_bytes = nesp_rx_frame + 4"]
    return lines


def sender():
    lines = ["", ".align 256",
             "; Send A as 8N1, %d cycles a bit. OUT0 must be at mark, and is left" % PERIOD,
             "; there for a whole bit before this returns. Destroys A and Y.",
             ".proc nesp_tx_byte", "    sta nesp_tx_data", "    lda #0",
             "    sta JOY1            ; start bit", "    lda nesp_tx_data"]
    lines += delay(PERIOD - 7)
    for bit in range(8):
        lines += ["    sta JOY1            ; bit %d" % bit,
                  "    lsr a" if bit < 7 else "    lda #OUT0_MARK"]
        lines += delay(PERIOD - 6)
    lines += ["    sta JOY1            ; stop bit"]
    lines += delay(PERIOD)
    lines += ["    rts", ".endproc", one_page("nesp_tx_byte")]
    return lines


def one_page(name):
    return '.assert >(%s) = >(* - 1), error, "%s crosses a page"' % (name, name)


def nibble_table():
    out = []
    for i in range(16):
        crc = i << 12
        for _ in range(4):
            crc = ((crc << 1) ^ CRC_POLY) if crc & 0x8000 else crc << 1
            crc &= 0xFFFF
        out.append(crc)
    return out


def crc_check():
    """The nibble method, as nesp.inc's routine does it, must give
    CRC-16/CCITT-FALSE's check value."""
    nib = nibble_table()
    crc = 0xFFFF
    for byte in b"123456789":
        crc ^= byte << 8
        for _ in range(2):
            crc = ((crc << 4) & 0xFFFF) ^ nib[crc >> 12]
    assert crc == 0x29B1


def main(path):
    crc_check()
    lines = ["; Generated by tools/gen_link.py. Do not edit.", "", '.segment "RXTX"']
    lines += receiver() + sender()
    nib = nibble_table()
    lines += ["", "; CRC-16/CCITT-FALSE, a nibble at a time (NESP_CRC_NIBBLE): entry i is",
              "; what the polynomial adds for the top 4 bits i shifted out"]
    for name, part in (("nesp_crc_nib_hi", lambda v: v >> 8), ("nesp_crc_nib_lo", lambda v: v & 0xFF)):
        lines.append("%s:" % name)
        lines.append("    .byte " + ", ".join("$%02X" % part(v) for v in nib))
    with open(path, "w") as handle:
        handle.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main(sys.argv[1])
