#!/usr/bin/env python3
"""The nesp32 link and the clock it sets, on py65 with a model of the line.

The model is written from nesp32's docs/PROTOCOL.md, not from the ROM: the
console sends 8N1 on OUT0 ($4016 bit 0) at 21 CPU cycles a bit; a nesp32
answers a good request (marker $4E, CRC-16/CCITT-FALSE) after a delay, 8N2,
on D0 of $4017, which the port inverts.  The test is the nesp32: it answers
SYS HELLO and SYS TIME, or stays silent.

It checks the hello and the time exchanges, the retry and give-up rules,
that an exchange fits in the frame it is made in, that OUT0 rests high,
and the local time worked out for time zones and summer time rules against
Python's zoneinfo over many instants, the changeover hours included.
"""
import datetime
import os
import random
import re
import sys
import unittest
from zoneinfo import ZoneInfo
from py65.devices.mpu6502 import MPU

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROM = os.path.join(ROOT, 'build', 'nesos.nes')
LBL = os.path.join(ROOT, 'build', 'nesos.lbl')

PERIOD = 21
FPS = 0x20
FRAME_LO = 0x15
TICK = 0x22
CLK_SEC, CLK_MIN, CLK_HOUR = 0x23, 0x24, 0x25
SET_TZ, SET_DST = 0x640A, 0x640B
NTSC_FRAME = 29780
PADQ_HEAD, PADQ_TAIL = 0x2A, 0x2B
ACCESS = 3              # sta/lda/bit abs touch the bus on their 4th cycle


def labels():
    out = {}
    for line in open(LBL):
        m = re.match(r'al ([0-9A-F]+) \.(\w+)', line)
        if m:
            out[m.group(2)] = int(m.group(1), 16)
    return out


def crc16(data):
    crc = 0xFFFF
    for b in data:
        crc ^= b << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) if crc & 0x8000 else crc << 1
            crc &= 0xFFFF
    return crc


class Nesp32:
    """The far end of the line."""

    def __init__(self, present=True, known=True, seconds=0, latency=900, site=None):
        self.present, self.known, self.seconds = present, known, seconds
        self.site = site or {}          # URL -> (status, body), for HTTP
        self.url = b''
        self.fetch = None               # (id, polls left, status, body)
        self.http_ids = set()
        self.latency = latency          # cycles from a request's end to the reply
        self.edges = [(0, 1)]           # OUT0: (cycle, level)
        self.decoded_to = 0
        self.rx = []                    # bytes heard
        self.reply = None               # (start cycle, bytes)
        self.requests = []              # (service, op, payload)
        self.low_since = None
        self.longest_low = 0
        self.services = {1, 6, 7}       # NET, KBD, HTTP (SYS is always)

    # ---- console -> nesp32 ----
    def write(self, value, cyc):
        level = value & 1
        if level != self.edges[-1][1]:
            self.edges.append((cyc, level))
            if level == 0:
                self.low_since = cyc
            elif self.low_since is not None:
                self.longest_low = max(self.longest_low, cyc - self.low_since)

    def level_at(self, cyc):
        lv = 1
        for c, l in self.edges:
            if c > cyc:
                break
            lv = l
        return lv

    def decode(self, now):
        """UART bytes whose stop bit is over by `now`."""
        t = self.decoded_to
        while True:
            start = None
            for c, l in self.edges:
                if c >= t and l == 0:
                    start = c
                    break
            if start is None or start + 10 * PERIOD > now:
                return
            value = 0
            for k in range(8):
                value |= self.level_at(start + int((1.5 + k) * PERIOD)) << k
            stop = self.level_at(start + int(9.5 * PERIOD))
            self.decoded_to = start + int(9.5 * PERIOD)
            t = self.decoded_to
            if stop == 1:
                self.byte(value, start + int(9.5 * PERIOD))
            else:
                self.rx = []            # a break or noise: start over

    def byte(self, value, cyc):
        self.rx.append(value)
        while self.rx and self.rx[0] != 0x4E:
            self.rx.pop(0)
        if len(self.rx) >= 5 and len(self.rx) == 7 + self.rx[4]:
            frame, self.rx = self.rx, []
            body = frame[1:-2]
            if crc16(bytes(body)) != (frame[-2] << 8 | frame[-1]):
                return
            svc, op, seq, n = frame[1], frame[2], frame[3], frame[4]
            payload = frame[5:5 + n]
            self.requests.append((svc, op, bytes(payload)))
            if self.present:
                self.answer(svc, op, seq, payload, cyc)

    def answer(self, svc, op, seq, payload, cyc):
        status = 0
        if svc == 0 and op == 0:
            data = [1, 0, 4, 0, 2, 120, 0]         # protocol, 0.4.0, StickS3
            lacks = [s for s in payload[7:] if s not in self.services]
            if lacks:                               # NO_SERVICE, and which
                status, data = 0x80, data[:6] + [len(lacks)] + lacks
        elif svc == 0 and op == 4:
            s = self.seconds
            data = [1 if self.known else 0, s & 255, s >> 8 & 255, s >> 16 & 255, s >> 24 & 255]
        elif svc == 7:
            data = self.http(op, bytes(payload))
            data = data[:31]                        # the hello's REPLY_MAX
        elif svc in (1, 6) and hasattr(self, 'service'):
            status, data = self.service(svc, op, bytes(payload))
        else:
            status, data = 0x81, []
        body = [svc, status, seq, len(data)] + data
        c = crc16(bytes(body))
        frame = [0xA5] + body + [c >> 8, c & 255]
        self.reply = (cyc + self.latency, frame)

    def http(self, op, p):
        """nesp32's HTTP service, from docs/PROTOCOL.md"""
        def state():
            if not self.fetch:
                return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
            fid, polls, code, body = self.fetch
            st = 2 if polls > 0 else 4
            held = min(len(body), 2048)
            return [st, fid, code & 255, code >> 8, len(body) & 255, len(body) >> 8 & 255, 0, 0,
                    held & 255, held >> 8, 0, 0]
        if op == 0:                                 # URL: AT, TEXT
            at = p[0]
            self.url = self.url[:at] + p[1:]
            return [0]
        if op == 1:                                 # GET: ID
            fid = p[0]
            if fid not in self.http_ids:
                self.http_ids.add(fid)
                code, body = self.site.get(self.url.decode(), (404, b'not found'))
                self.fetch = [fid, 3, code, body]
            return state()
        if op == 2:                                 # STATE
            if self.fetch and self.fetch[1] > 0:
                self.fetch[1] -= 1
            return state()
        if op == 3:                                 # READ: OFFSET[2], COUNT
            off, count = p[0] | p[1] << 8, p[2]
            body = self.fetch[3][:2048]
            return [4, p[0], p[1]] + list(body[off:off + count])
        return []

    # ---- nesp32 -> console ----
    def read(self, cyc):
        self.decode(cyc)
        level = 1
        if self.reply:
            start, frame = self.reply
            i, r = divmod(cyc - start, 11 * PERIOD)
            if cyc >= start and i < len(frame):
                bit = r // PERIOD
                if bit == 0:
                    level = 0
                elif bit <= 8:
                    level = frame[i] >> (bit - 1) & 1
        return 0x40 | (0 if level else 1)       # D0 inverted, open bus above


class Bus:
    def __init__(self, prg, line):
        self.mem = bytearray(0x10000)
        self.mem[0x8000:] = prg[-0x8000:]      # banks 6-7
        self.line = line
        self.mpu = None

    def __getitem__(self, a):
        if isinstance(a, slice):
            return [self[i] for i in range(*a.indices(0x10000))]
        if a == 0x4017:
            return self.line.read(self.mpu.processorCycles + ACCESS)
        return self.mem[a]

    def __setitem__(self, a, v):
        if isinstance(a, slice):
            for i, x in zip(range(*a.indices(0x10000)), v):
                self[i] = x
            return
        if a == 0x4016:
            self.line.write(v, self.mpu.processorCycles + ACCESS)
        if a < 0x8000:
            self.mem[a] = v


class Console:
    def __init__(self, line, tz=0, dst=0):
        self.lab = labels()
        prg = open(ROM, 'rb').read()[16:]
        self.bus = Bus(prg, line)
        self.mpu = MPU(memory=self.bus)
        self.bus.mpu = self.mpu
        self.line = line
        self.m = self.bus.mem
        self.m[FPS] = 60
        self.m[SET_TZ] = tz & 0xFF
        self.m[SET_DST] = dst
        self.bus[0x4016] = 1            # as reset leaves it
        self.call('net_init')

    def call(self, name, limit=200000):
        sentinel = 0x0300
        self.m[0x01FF], self.m[0x01FE] = (sentinel - 1) >> 8, (sentinel - 1) & 0xFF
        self.mpu.sp = 0xFD
        self.mpu.pc = self.lab[name]
        c0 = self.mpu.processorCycles
        for _ in range(limit):
            if self.mpu.pc == sentinel:
                return self.mpu.processorCycles - c0
            self.mpu.step()
        raise RuntimeError(name + ' did not return')

    def frame(self):
        """The link's part of one NMI; returns its cycles.  The rest of the
        frame passes on the line's clock."""
        cost = self.call('net_poll')
        self.mpu.processorCycles += NTSC_FRAME - cost
        self.m[FRAME_LO] = (self.m[FRAME_LO] + 1) & 0xFF
        return cost

    def state(self):
        return net(self, 'net_state')


def net(c, name, n=1):
    base = {'net_state': 0, 'net_wait': 1, 'net_miss': 3, 'net_known': 4, 'net_conv': 5,
            'net_utc': 6, 'date_year': 10, 'date_mon': 12, 'date_day': 13,
            'date_wday': 14, 'date_dst': 15}[name] + 0x6590
    v = 0
    for i in range(n):
        v |= c.m[base + i] << (8 * i)
    return v


NOW = 1796256000 + 12 * 3600 + 34 * 60 + 56     # 2026-12-03 12:34:56 UTC


class Link(unittest.TestCase):
    def test_hello_then_time_then_clock(self):
        line = Nesp32(seconds=NOW)
        c = Console(line, tz=-24, dst=2)        # UTC-6:00, US rule: Chicago
        worst = 0
        for _ in range(40):
            worst = max(worst, c.frame())
        self.assertEqual(line.requests[0][:2], (0, 0))
        self.assertEqual(line.requests[0][2], bytes([1]) + b'ND32' + bytes([1, 0x1F, 0x07, 0x06]))  # + HTTP, KBD
        self.assertEqual(line.requests[1], (0, 4, b''))
        self.assertEqual(net(c, 'net_known'), 1)
        self.assertEqual((c.m[CLK_HOUR], c.m[CLK_MIN], c.m[CLK_SEC]), (6, 34, 56))
        self.assertEqual((net(c, 'date_year', 2), net(c, 'date_mon'), net(c, 'date_day'),
                          net(c, 'date_wday')), (2026, 12, 3, 4))
        print('\nlongest frame of the link: %d cycles' % worst)
        self.assertLess(worst, 20000)
        self.assertEqual(c.line.level_at(c.mpu.processorCycles), 1, 'OUT0 rests at mark')

    def test_resync_every_minute(self):
        line = Nesp32(seconds=NOW)
        c = Console(line)
        when = []
        for f in range(7400):
            n = len(line.requests)
            c.frame()
            if len(line.requests) > n:
                when.append((f, line.requests[-1][:2]))
        times = [f for f, r in when if r == (0, 4)]
        self.assertEqual(len(times), 3, when)
        for a, b in zip(times, times[1:]):
            self.assertTrue(3595 <= b - a <= 3605, b - a)

    def test_no_nesp32(self):
        line = Nesp32(present=False)
        c = Console(line)
        worst = 0
        for _ in range(1000):
            worst = max(worst, c.frame())
        hellos = [r for r in line.requests if r[:2] == (0, 0)]
        self.assertTrue(6 <= len(hellos) <= 12, len(hellos))   # 3 tries, then 5 s
        self.assertEqual(c.state(), 0)
        self.assertEqual(net(c, 'net_known'), 0)
        print('\nno nesp32: worst frame %d cycles' % worst)
        self.assertLess(worst, 22000)

    def test_time_not_known_yet(self):
        line = Nesp32(known=False)
        c = Console(line)
        for _ in range(100):
            c.frame()
        self.assertEqual(c.state(), 3)
        self.assertEqual(net(c, 'net_known'), 0)
        line.known, line.seconds = True, NOW
        for _ in range(200):
            c.frame()
        self.assertEqual(net(c, 'net_known'), 1)
        self.assertEqual(c.m[CLK_HOUR], 12)

    def test_unplugged_then_back(self):
        line = Nesp32(seconds=NOW)
        c = Console(line)
        for _ in range(40):
            c.frame()
        line.present = False
        for _ in range(3700):
            c.frame()
        self.assertEqual(c.state(), 0)
        self.assertEqual(net(c, 'net_known'), 1, 'the clock keeps its time')
        line.present, line.seconds = True, NOW + 100
        for _ in range(400):
            c.frame()
        self.assertEqual(c.state(), 2)
        self.assertEqual(c.m[CLK_MIN], 36)

    def test_slow_reply(self):
        line = Nesp32(seconds=NOW, latency=6000)      # 3.4 ms: within the wait (4.15)
        c = Console(line)
        for _ in range(40):
            c.frame()
        self.assertEqual(net(c, 'net_known'), 1)
        line2 = Nesp32(seconds=NOW, latency=9000)     # 5 ms: past it, never heard
        c2 = Console(line2)
        for _ in range(40):
            c2.frame()
        self.assertEqual(net(c2, 'net_known'), 0)


F_STATE, FETCH_URL, FILEBUF = 0x65E2, 0x0700, 0x0400
URL = 'https://raw.githubusercontent.com/Trevor792221/Ninten-dos32/program/spin/spin.nxe'


class Download(unittest.TestCase):
    """install's download: the NMI's part (fetch_a.s, fetch_b.s)"""

    def start(self, line, url=URL):
        c = Console(line)
        for _ in range(40):                     # hello, time
            c.frame()
        for i, ch in enumerate(url.encode()):
            c.m[FETCH_URL + i] = ch
        c.m[F_STATE + 2] = len(url)             # f_urllen
        c.m[F_STATE + 1] = 0                    # f_at
        c.m[F_STATE + 11] = 0                   # f_miss
        c.m[F_STATE + 3] += 1                   # f_id
        c.m[F_STATE] = 1                        # F_URL
        return c

    def run_until_done(self, c, frames=600):
        worst = 0
        for _ in range(frames):
            worst = max(worst, c.frame())
            if c.m[F_STATE] >= 5:
                break
        return worst

    def test_download(self):
        body = bytes(range(256)) * 2 + b'NX-end'
        line = Nesp32(seconds=NOW, site={URL: (200, body)})
        c = self.start(line)
        worst = self.run_until_done(c)
        self.assertEqual(c.m[F_STATE], 5)
        self.assertEqual(line.url.decode(), URL)
        self.assertEqual(bytes(c.m[FILEBUF:FILEBUF + len(body)]), body)
        self.assertEqual(c.m[F_STATE + 4] | c.m[F_STATE + 5] << 8, len(body))
        print('\ndownload: worst frame %d cycles' % worst)
        self.assertLess(worst, 22000)

    def test_not_found(self):
        line = Nesp32(seconds=NOW, site={})
        c = self.start(line)
        self.run_until_done(c)
        self.assertEqual(c.m[F_STATE], 0x80 + 3)                     # F_EHTTP
        self.assertEqual(c.m[F_STATE + 8] | c.m[F_STATE + 9] << 8, 404)

    def test_too_big(self):
        line = Nesp32(seconds=NOW, site={URL: (200, b'x' * 769)})
        c = self.start(line)
        self.run_until_done(c)
        self.assertEqual(c.m[F_STATE], 0x80 + 4)                     # F_EBIG

    def test_no_nesp32(self):
        line = Nesp32(present=False)
        c = self.start(line)
        self.run_until_done(c)
        self.assertEqual(c.m[F_STATE], 0x80 + 1)                     # F_ENONESP

    def test_time_waits(self):
        body = b'NX' + bytes(300)
        line = Nesp32(seconds=NOW, site={URL: (200, body)})
        c = self.start(line)
        n = len(line.requests)
        self.run_until_done(c)
        self.assertTrue(all(r[0] == 7 for r in line.requests[n:]), 'nothing else meanwhile')
        for _ in range(4000):
            c.frame()
        self.assertIn((0, 4), [r[:2] for r in line.requests[-5:]], 'then the clock again')


class LocalTime(unittest.TestCase):
    ZONES = [('UTC', 0, 0), ('America/Chicago', -24, 2), ('America/New_York', -20, 2),
             ('America/Los_Angeles', -32, 2), ('America/Phoenix', -28, 0),
             ('Europe/Berlin', 4, 3), ('Europe/London', 0, 3), ('Europe/Helsinki', 8, 3),
             ('Asia/Kolkata', 22, 0), ('Asia/Kathmandu', 23, 0), ('Asia/Tokyo', 36, 0),
             ('Pacific/Kiritimati', 56, 0), ('Etc/GMT+12', -48, 0)]

    def convert(self, c, t):
        for i in range(4):
            c.m[0x6596 + i] = t >> (8 * i) & 255
        c.call('net_local')
        return (net(c, 'date_year', 2), net(c, 'date_mon'), net(c, 'date_day'),
                c.m[CLK_HOUR], c.m[CLK_MIN], c.m[CLK_SEC], net(c, 'date_wday'))

    def expect(self, zone, t):
        d = datetime.datetime.fromtimestamp(t, ZoneInfo(zone))
        return (d.year, d.month, d.day, d.hour, d.minute, d.second, (d.weekday() + 1) % 7)

    def instants(self, zone):
        rnd = random.Random(zone)
        # today's rules: from 2011 (zoneinfo knows the older ones too)
        ts = [1709208000, 4102444799]                          # 2024-02-29, 2099
        if zone == 'UTC':
            ts += [0, 951782400, 1234567890]                   # 1970, 2000-02-29
        ts += [rnd.randrange(1293840000, 4102444800) for _ in range(150)]
        z = ZoneInfo(zone)                                     # around every changeover
        for year in (2024, 2026, 2027, 2031):
            t = int(datetime.datetime(year, 1, 1, tzinfo=datetime.timezone.utc).timestamp())
            prev = z.utcoffset(datetime.datetime.fromtimestamp(t, z))
            for h in range(0, 366 * 24, 1):
                u = t + h * 3600
                off = datetime.datetime.fromtimestamp(u, z).utcoffset()
                if off != prev:
                    ts += [u - 3600 - 1, u - 1, u, u + 1, u + 3599]
                    prev = off
        return ts

    def test_zones(self):
        cycles = 0
        for zone, tz, dst in self.ZONES:
            c = Console(Nesp32(), tz=tz, dst=dst)
            for t in self.instants(zone):
                got = self.convert(c, t)
                self.assertEqual(got, self.expect(zone, t), (zone, t))
            c0 = c.mpu.processorCycles
            self.convert(c, NOW)
            cycles = max(cycles, c.mpu.processorCycles - c0)
        print('\nlocal time: %d cycles at the most' % cycles)
        self.assertLess(cycles, 20000)


class Keys(Nesp32):
    """A nesp32 with a Bluetooth keyboard connected (KBD, docs/PROTOCOL.md)."""

    def __init__(self, typed=b'', kbd=4, **kw):
        super().__init__(seconds=NOW, **kw)
        self.typed = list(typed)
        self.kbd = kbd
        self.keys_asked = 0
        self.held = None                # the last KEYS reply, for nesp_again
        self.drop = 0                   # replies to lose

    def service(self, svc, op, p):
        if svc == 6 and op == 0:
            return 0, [self.kbd, 0, 7] + list(b'K3 Mini')
        if svc == 6 and op == 1:
            self.keys_asked += 1
            n = min(16, len(self.typed))
            keys, self.typed = self.typed[:n], self.typed[n:]
            return 0, [n] + keys
        return 0x81, []

    def answer(self, svc, op, seq, payload, cyc):
        if svc == 6 and op == 1 and self.held and self.held[0] == seq:
            data = self.held[1]                     # the same request again
            body = [svc, 0, seq, len(data)] + data
            c = crc16(bytes(body))
            self.reply = (cyc + self.latency, [0xA5] + body + [c >> 8, c & 255])
        else:
            super().answer(svc, op, seq, payload, cyc)
            if svc == 6 and op == 1:
                f = self.reply[1]
                self.held = (seq, f[5:5 + f[4]])
        if self.drop:
            self.drop -= 1
            self.reply = None


class BtKeyboard(unittest.TestCase):
    """A Bluetooth keyboard's keys into the queues getkey reads (btkbd.s)"""

    KBQ, KBQ_HEAD, KBQ_TAIL = 0x63E4, 0x3A, 0x3B

    def kbq(self, c):
        out = []
        while c.m[self.KBQ_TAIL] != c.m[self.KBQ_HEAD]:
            out.append(c.m[self.KBQ + c.m[self.KBQ_TAIL]])
            c.m[self.KBQ_TAIL] = (c.m[self.KBQ_TAIL] + 1) & 7
        return bytes(out)

    def pads(self, c):
        q, h, t = c.lab['padq'], PADQ_HEAD, PADQ_TAIL
        out = []
        while c.m[t] != c.m[h]:
            out.append(c.m[q + c.m[t]])
            c.m[t] = (c.m[t] + 1) & 7
        return out

    def test_typing(self):
        line = Keys(b'dir\n')
        c = Console(line)
        worst = 0
        for _ in range(600):
            worst = max(worst, c.frame())
        self.assertEqual(self.kbq(c), b'dir\r')        # Enter is KEY_ENTER
        print('\nkeyboard: worst frame %d cycles' % worst)
        self.assertLess(worst, 22000)

    def test_more_than_the_queue_holds(self):
        text = b'echo the quick brown fox jumps\n'
        line = Keys(text)
        c = Console(line)
        got = b''
        for _ in range(900):
            c.frame()
            for _ in range(3):                          # a slow reader
                if c.m[self.KBQ_TAIL] != c.m[self.KBQ_HEAD]:
                    got += bytes([c.m[self.KBQ + c.m[self.KBQ_TAIL]]])
                    c.m[self.KBQ_TAIL] = (c.m[self.KBQ_TAIL] + 1) & 7
        got += self.kbq(c)
        self.assertEqual(got, text.replace(b'\n', b'\r'))

    def test_waits_while_the_console_is_busy(self):
        line = Keys(b'abcdefghijklmnopqrstuvwxyz')
        c = Console(line)
        for _ in range(600):                            # nobody reads
            c.frame()
        asked = line.keys_asked
        self.assertEqual(len(line.typed), 10)           # 16 taken, 10 still there
        for _ in range(60):
            c.frame()
        self.assertEqual(line.keys_asked, asked)        # none asked for meanwhile
        got = b''
        for _ in range(120):
            got += self.kbq(c)
            c.frame()
        self.assertEqual(got + self.kbq(c), b'abcdefghijklmnopqrstuvwxyz')

    def test_keys_leave_xs1_alone(self):
        # build 15 kept XS-1's settings at $65F0, the keys' buffer
        line = Keys(b'XS profile 0123456789')
        c = Console(line)
        for i in range(16):
            c.m[0x7FB0 + i] = 0xA0 + i                  # XS-1's (nesos.inc XSW)
        for _ in range(600):
            c.frame()
            self.kbq(c)
        self.assertEqual(list(c.m[0x7FB0:0x7FC0]), [0xA0 + i for i in range(16)])

    def test_controller_keys(self):
        line = Keys(bytes([0x11, 0x12, 0x13, 0x14, 0x1B, 0x17, 0x18, 0x08, 0x09]))
        c = Console(line)
        for _ in range(600):
            c.frame()
        self.assertEqual(self.pads(c), [0x08, 0x04, 0x02, 0x01, 0x40, 0x10, 0x20])
        self.assertEqual(self.kbq(c), b'\x08 ')

    def test_lost_reply_loses_no_keys(self):
        line = Keys(b'')
        c = Console(line)
        for _ in range(400):                            # connected, polling
            c.frame()
        line.typed = list(b'hello')
        line.drop = 1
        for _ in range(120):
            c.frame()
        self.assertEqual(self.kbq(c), b'hello')

    def test_no_keyboard_connected(self):
        line = Keys(b'x', kbd=3)                        # paired, asleep
        c = Console(line)
        for _ in range(1200):
            c.frame()
        self.assertEqual(line.keys_asked, 0)
        states = [r for r in line.requests if r[:2] == (6, 0)]
        self.assertLessEqual(len(states), 12)           # every 2 seconds
        line.kbd = 4                                    # a key wakes it
        for _ in range(200):
            c.frame()
        self.assertEqual(self.kbq(c), b'x')

    def test_firmware_with_no_kbd(self):
        line = Keys(b'x')
        line.services = {7}
        c = Console(line)
        for _ in range(900):
            c.frame()
        hellos = [p for svc, op, p in line.requests if (svc, op) == (0, 0)]
        self.assertEqual(hellos[0][7:], bytes([7, 6]))
        self.assertEqual(hellos[-1][7:], bytes([7]))    # again, without KBD
        self.assertGreaterEqual(c.state(), 2)           # linked: the clock works
        self.assertEqual(net(c, 'date_year', 2), 2026)
        self.assertFalse([r for r in line.requests if r[0] == 6])


if __name__ == '__main__':
    unittest.main(verbosity=2)
