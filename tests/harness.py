"""Drive NESOS in the cynes emulator through its on-screen keyboard."""
import os
import re
from cynes import NES, NES_INPUT_A, NES_INPUT_B, NES_INPUT_START, NES_INPUT_SELECT
from cynes import NES_INPUT_UP, NES_INPUT_DOWN, NES_INPUT_LEFT, NES_INPUT_RIGHT

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROM = os.path.join(ROOT, 'build', 'nesos.nes')

BS, ENTER, SHIFT = '\x08', '\x0d', '\x0e'
LOWER = ['1234567890-=/' + BS, "qwertyuiop[];'", 'asdfghjkl,.?!' + ENTER,
         SHIFT + 'zxcvbnm<>*+_ ']
UPPER = ['!@#$%^&*()_+\\' + BS, 'QWERTYUIOP{}:"', 'ASDFGHJKL`~|!' + ENTER,
         SHIFT + 'ZXCVBNM<>*+_ ']
ROWS, COLS = 4, 14

# zero page / memory locations (see src/nesos.inc)
KB_ROW, KB_COL, KB_SHIFT = 0x42, 0x43, 0x44
SCREEN = 0x6000
KBQ, KBQ_HEAD, KBQ_TAIL = 0x63E4, 0x3A, 0x3B
PROMPTS = ('* ', 'guess? ', '] ')
SHELL_PROMPT = re.compile(r'^C:\\[A-Z]*>')     # C:\>, C:\SYSTEM>


def prompt_len(line):
    """Length of the prompt the line starts with, or None."""
    m = SHELL_PROMPT.match(line)
    if m:
        return m.end()
    for p in PROMPTS:
        if line.startswith(p):
            return len(p)
    return None


class Sim:
    def __init__(self, rom=ROM):
        self.nes = NES(rom)
        self.frame = None
        self.wait_boot()

    def wait_boot(self, limit=900):
        """Step through the boot screen until the shell prompt is up."""
        booting = False                 # after a reset the old prompt is
        for _ in range(limit):          # still on screen for a moment
            self.step()
            term = self.terminal()
            booting = booting or term[0] == 'NINTEN-DOS 32 starting up.'
            lines = [l for l in term if l]
            if booting and SHELL_PROMPT.match(lines[-1]):
                self.settle(5)
                return
        raise AssertionError('no shell prompt after boot:\n' + '\n'.join(self.terminal()))

    def step(self, n=1):
        for _ in range(n):
            self.frame = self.nes.step()
        assert not self.nes.has_crashed, 'CPU crashed'

    def press(self, buttons, hold=2, release=2):
        self.nes.controller = buttons
        self.step(hold)
        self.nes.controller = 0
        self.step(release)

    # ---- screen ------------------------------------------------------------
    def row(self, r, raw=False):
        b = [self.nes[SCREEN + r * 32 + c] for c in range(32)]
        if raw:
            return b
        return ''.join(chr(x & 0x7F) if 32 <= (x & 0x7F) < 127 else '#' for x in b)

    def screen(self):
        return [self.row(r) for r in range(30)]

    def terminal(self):
        return [self.row(r)[1:31].rstrip() for r in range(4, 22)]

    def settle(self, frames=30):
        """Let the shell finish and the NMI flush all dirty rows."""
        self.step(frames)

    # ---- typing ------------------------------------------------------------
    def _find(self, ch):
        shift = self.nes[KB_SHIFT]
        tables = [(shift, UPPER if shift else LOWER), (1 - shift, LOWER if shift else UPPER)]
        for s, t in tables:
            for r, line in enumerate(t):
                c = line.find(ch)
                if c >= 0:
                    return r, c, s
        raise ValueError('no key for %r' % ch)

    def key(self, ch):
        if ch == '\n':
            self.press(NES_INPUT_START)
            return
        if ch == BS:
            self.press(NES_INPUT_B)
            return
        r, c, s = self._find(ch)
        if self.nes[KB_SHIFT] != s:
            self.press(NES_INPUT_SELECT)
        cr, cc = self.nes[KB_ROW], self.nes[KB_COL]
        dr = (r - cr) % ROWS
        btn = NES_INPUT_DOWN
        if dr > ROWS // 2:
            dr, btn = ROWS - dr, NES_INPUT_UP
        for _ in range(dr):
            self.press(btn)
        dc = (c - cc) % COLS
        btn = NES_INPUT_RIGHT
        if dc > COLS // 2:
            dc, btn = COLS - dc, NES_INPUT_LEFT
        for _ in range(dc):
            self.press(btn)
        assert (self.nes[KB_ROW], self.nes[KB_COL]) == (r, c), 'cursor lost'
        self.press(NES_INPUT_A)

    def type(self, text):
        for ch in text:
            self.key(ch)

    def enter(self, cmd, settle=40):
        """Type a command and press START without parsing the output."""
        self.type(cmd)
        self.press(NES_INPUT_START)
        self.settle(settle)

    def put_file(self, name, data):
        """Write a file onto the disk (NOSFS in WRAM) as fs_save would."""
        FS_DIR, FS_FAT, FS_DATA, NBLK, NDIR = 0x6410, 0x6510, 0x6600, 36, 16
        nes = self.nes
        free = [b for b in range(NBLK) if nes[FS_FAT + b] == 0xFE]
        need = max(1, (len(data) + 127) // 128)
        assert len(free) >= need, 'disk full'
        blocks = free[:need]
        for i, b in enumerate(blocks):
            chunk = data[i * 128:(i + 1) * 128]
            for j, v in enumerate(chunk):
                nes[FS_DATA + b * 128 + j] = v
            nes[FS_FAT + b] = blocks[i + 1] if i + 1 < len(blocks) else 0xFF
        for e in range(NDIR):
            if nes[FS_DIR + e * 16] == 0:
                break
        else:
            raise AssertionError('directory full')
        base = FS_DIR + e * 16
        nes[base + 8] = blocks[0]
        nes[base + 9] = len(data) & 0xFF
        nes[base + 10] = len(data) >> 8
        for j in range(7, -1, -1):          # name byte 0 last
            nes[base + j] = ord(name[j]) if j < len(name) else 0

    def kbd(self, text, settle=40):
        """Type through the Family BASIC keyboard queue (much faster than
        the on-screen keyboard).  '\\n' is RETURN."""
        for ch in text:
            waited = 0
            while (self.nes[KBQ_HEAD] + 1) & 7 == self.nes[KBQ_TAIL]:
                self.step(1)            # queue full: let the shell drain it
                waited += 1
                assert waited < 600, 'keyboard queue not drained'
            h = self.nes[KBQ_HEAD]
            self.nes[KBQ + h] = 13 if ch == '\n' else ord(ch)
            self.nes[KBQ_HEAD] = (h + 1) & 7
            self.step(1)
        self.settle(settle)

    def run(self, cmd, settle=40, fast=False):
        """Type a command, press START, return terminal lines it produced."""
        before = self.terminal()
        if fast:
            self.kbd(cmd + '\n', settle)
        else:
            self.type(cmd)
            self.press(NES_INPUT_START)
            self.settle(settle)
        after = self.terminal()
        shown = ''
        for ch in cmd:
            shown = shown[:-1] if ch == BS else shown + ch
        cmd = shown
        # locate the command line and return the lines after it
        for i in range(len(after) - 1, -1, -1):
            n = prompt_len(after[i])
            if n is not None and after[i][n:].rstrip() == cmd.rstrip():
                return after[i + 1:]
        raise AssertionError('command line not found:\n' + '\n'.join(after))

    def save_png(self, path):
        from PIL import Image
        Image.fromarray(self.frame).resize((512, 480), Image.NEAREST).save(path)
