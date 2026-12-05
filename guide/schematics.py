"""XS-1's schematics, drawn as SVG for the wiring guide (make_guide.py)
and for ../wiring.svg.

Part numbers are the guide's and SPEC.md's (section 2).
"""

FONT = "DejaVu Sans, Arial, sans-serif"
INK = "#1b1b1b"
WIRE = "#1b1b1b"
NOTE = "#555"
HI = "#c0392b"          # a pin XS-1 uses
FILL = "#fbfaf7"


class Sheet:
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.out = []

    # ---- basics ---------------------------------------------------------------------
    def add(self, s):
        self.out.append(s)

    def line(self, *pts, color=WIRE, width=2):
        p = " ".join("%g,%g" % xy for xy in pts)
        self.add('<polyline points="%s" fill="none" stroke="%s" stroke-width="%g" '
                 'stroke-linejoin="round" stroke-linecap="round"/>' % (p, color, width))

    def dot(self, x, y):
        self.add('<circle cx="%g" cy="%g" r="4" fill="%s"/>' % (x, y, WIRE))

    def text(self, x, y, s, size=13, anchor="start", color=INK, weight="normal", italic=False):
        st = ' font-style="italic"' if italic else ''
        self.add('<text x="%g" y="%g" font-family="%s" font-size="%g" text-anchor="%s" '
                 'fill="%s" font-weight="%s"%s>%s</text>' % (x, y, FONT, size, anchor, color,
                                                             weight, st, s))

    def box(self, x, y, w, h, fill=FILL, stroke=INK, rx=6, width=2, dash=None):
        d = ' stroke-dasharray="%s"' % dash if dash else ''
        self.add('<rect x="%g" y="%g" width="%g" height="%g" rx="%g" fill="%s" stroke="%s" '
                 'stroke-width="%g"%s/>' % (x, y, w, h, rx, fill, stroke, width, d))

    # ---- parts ----------------------------------------------------------------------
    def resistor(self, x1, y1, x2, y2, ref, value, side=1):
        """A resistor (a box) between two points on a straight line."""
        if x1 == x2:                                   # vertical
            my = (y1 + y2) / 2
            self.line((x1, y1), (x1, my - 22))
            self.line((x1, my + 22), (x1, y2))
            self.box(x1 - 8, my - 22, 16, 44, fill="#fff", rx=2)
            tx = x1 + 14 * side
            a = "start" if side > 0 else "end"
            self.text(tx, my - 3, ref, 13, a, weight="bold")
            self.text(tx, my + 13, value, 12, a)
        else:                                          # horizontal
            mx = (x1 + x2) / 2
            self.line((x1, y1), (mx - 22, y1))
            self.line((mx + 22, y1), (x2, y1))
            self.box(mx - 22, y1 - 8, 44, 16, fill="#fff", rx=2)
            ty = y1 - 14 if side > 0 else y1 + 26
            self.text(mx, ty - (14 if side > 0 else 0), ref, 13, "middle", weight="bold")
            self.text(mx, ty + (0 if side > 0 else 14), value, 12, "middle")

    def capacitor(self, x1, y1, x2, y2, ref, value, side=1):
        if x1 == x2:
            my = (y1 + y2) / 2
            self.line((x1, y1), (x1, my - 5))
            self.line((x1, my + 5), (x1, y2))
            self.line((x1 - 14, my - 5), (x1 + 14, my - 5), width=3)
            self.line((x1 - 14, my + 5), (x1 + 14, my + 5), width=3)
            tx = x1 + 20 * side
            a = "start" if side > 0 else "end"
            self.text(tx, my - 3, ref, 13, a, weight="bold")
            self.text(tx, my + 13, value, 12, a)
        else:
            mx = (x1 + x2) / 2
            self.line((x1, y1), (mx - 5, y1))
            self.line((mx + 5, y1), (x2, y1))
            self.line((mx - 5, y1 - 14), (mx - 5, y1 + 14), width=3)
            self.line((mx + 5, y1 - 14), (mx + 5, y1 + 14), width=3)
            self.text(mx, y1 - 34, ref, 13, "middle", weight="bold")
            self.text(mx, y1 - 20, value, 12, "middle")

    def gnd(self, x, y):
        self.line((x, y), (x, y + 8))
        self.line((x - 12, y + 8), (x + 12, y + 8))
        self.line((x - 7, y + 13), (x + 7, y + 13))
        self.line((x - 2, y + 18), (x + 2, y + 18))

    def supply(self, x, y, label):
        """A supply flag: the wire comes up to (x, y)."""
        self.line((x - 12, y), (x + 12, y), width=2.5)
        self.text(x, y - 7, label, 12, "middle", weight="bold")

    def net(self, x, y, label, right=True):
        """A net label: a flag at the end of a wire."""
        w = 8.2 * len(label) + 16
        if right:
            pts = [(x, y), (x + 10, y - 11), (x + w, y - 11), (x + w, y + 11), (x + 10, y + 11)]
            tx = x + 12
        else:
            pts = [(x, y), (x - 10, y - 11), (x - w, y - 11), (x - w, y + 11), (x - 10, y + 11)]
            tx = x - w + 4
        p = " ".join("%g,%g" % xy for xy in pts + [pts[0]])
        self.add('<polygon points="%s" fill="#fff4e0" stroke="%s" stroke-width="1.5"/>'
                 % (p, HI))
        self.text(tx, y + 4.5, label, 12, "start", color=HI, weight="bold")

    def jack(self, x, y, ref, label, facing="right"):
        """A 3.5 mm mono jack: tip (signal) and sleeve (ground) pins.
        Returns the tip and sleeve points."""
        self.box(x, y, 70, 70, fill="#eef3fb", stroke="#2b4c7e")
        self.text(x + 35, y - 22, ref, 13, "middle", weight="bold")
        self.text(x + 35, y - 8, label, 12, "middle", color=NOTE)
        cx = x + 35
        self.add('<circle cx="%g" cy="%g" r="12" fill="#fff" stroke="#2b4c7e" stroke-width="2"/>'
                 % (cx, y + 35))
        self.add('<circle cx="%g" cy="%g" r="4" fill="#2b4c7e"/>' % (cx, y + 35))
        if facing == "right":
            tip, sleeve = (x + 70, y + 20), (x + 70, y + 55)
            self.text(x + 64, y + 17, "T", 11, "end", color=NOTE)
            self.text(x + 64, y + 52, "S", 11, "end", color=NOTE)
        else:
            tip, sleeve = (x, y + 20), (x, y + 55)
            self.text(x + 6, y + 17, "T", 11, "start", color=NOTE)
            self.text(x + 6, y + 52, "S", 11, "start", color=NOTE)
        return tip, sleeve

    def comparator(self, x, y, ref="U2", part="LM393 (half A)"):
        """A comparator, its left edge at x, centre at y.  Returns the pins:
        plus, minus, out, vcc, gnd."""
        w, h = 120, 110
        pts = [(x, y - h / 2), (x, y + h / 2), (x + w, y)]
        p = " ".join("%g,%g" % xy for xy in pts + [pts[0]])
        self.add('<polygon points="%s" fill="#fff" stroke="%s" stroke-width="2.2"/>' % (p, INK))
        self.text(x + 12, y - 16, "+", 18, "start", weight="bold")
        self.text(x + 12, y + 30, "−", 18, "start", weight="bold")
        self.text(x + 40, y + 5, ref, 13, "start", weight="bold")
        self.text(x + w / 2, y + h / 2 + 46, part, 12, "middle", color=NOTE)
        plus, minus, out = (x, y - 22), (x, y + 22), (x + w, y)
        vcc, gnd = (x + 48, y - 32), (x + 48, y + 32)
        # pin numbers
        self.text(x - 6, y - 27, "3", 11, "end", color=NOTE)
        self.text(x - 6, y + 17, "2", 11, "end", color=NOTE)
        self.text(x + w + 6, y - 6, "1", 11, "start", color=NOTE)
        self.text(x + 54, y - 40, "8", 11, "start", color=NOTE)
        self.text(x + 54, y + 48, "4", 11, "start", color=NOTE)
        return plus, minus, out, vcc, gnd

    def switch(self, x1, y, x2, ref, label):
        mx = (x1 + x2) / 2
        self.line((x1, y), (mx - 20, y))
        self.line((mx + 20, y), (x2, y))
        self.add('<circle cx="%g" cy="%g" r="3.5" fill="#fff" stroke="%s" stroke-width="2"/>'
                 % (mx - 20, y, INK))
        self.add('<circle cx="%g" cy="%g" r="3.5" fill="#fff" stroke="%s" stroke-width="2"/>'
                 % (mx + 20, y, INK))
        self.line((mx - 22, y - 14), (mx + 22, y - 14), width=2)
        self.line((mx, y - 14), (mx, y - 24), width=2)
        self.text(mx, y - 32, ref, 13, "middle", weight="bold")
        self.text(mx, y + 22, label, 12, "middle", color=NOTE)

    def svg(self, extra=""):
        return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" %s>'
                % (self.w, self.h, extra) + "".join(self.out) + "</svg>")


# ---- the input stage: SAVE -> GP2 --------------------------------------------------------
def input_stage():
    s = Sheet(800, 470)
    tip, sleeve = s.jack(30, 165, "J1", "SAVE in")
    s.line(sleeve, (130, sleeve[1]), (130, 395))
    s.gnd(130, 395)
    row = 185                                   # the signal's row (= tip's)
    s.capacitor(tip[0], row, 215, row, "C1", "1 µF")
    A = (270, row)
    s.line((215, row), A)
    s.resistor(A[0], A[1], A[0], 85, "R1", "100 kΩ", side=-1)
    s.supply(A[0], 85, "3V3")
    s.resistor(A[0], A[1], A[0], 300, "R2", "100 kΩ", side=-1)
    s.gnd(A[0], 300)
    s.dot(*A)
    plus, minus, out, vcc, g = s.comparator(430, row + 22)
    s.line(A, plus)
    # hysteresis: R5 from + to the output, above
    H = (380, row)
    s.dot(*H)
    s.line(H, (380, 120))
    s.resistor(380, 120, 590, 120, "R5", "1 MΩ")
    O = (590, out[1])
    s.line((590, 120), O)
    s.line(out, O)
    s.dot(*O)
    # the reference: R3 / R4, C3, into -
    B = (390, 330)
    s.line(minus, (390, minus[1]), B)
    s.dot(*B)
    s.line(B, (320, 330))
    s.resistor(320, 330, 320, 250, "R3", "100 kΩ", side=1)
    s.supply(320, 250, "3V3")
    s.resistor(B[0], B[1], B[0], 410, "R4", "100 kΩ", side=-1)
    s.gnd(B[0], 410)
    s.line(B, (470, 330))
    s.capacitor(470, 330, 470, 410, "C3", "1 µF")
    s.gnd(470, 410)
    # power
    s.supply(vcc[0], 150, "")
    s.line(vcc, (vcc[0], 150))
    s.text(vcc[0] - 14, 146, "5V", 12, "end", weight="bold")
    s.line(g, (g[0], 262))
    s.gnd(g[0], 262)
    # the output: pull-up R6, on to GP2
    s.line(O, (650, O[1]))
    P = (650, O[1])
    s.dot(*P)
    s.resistor(650, P[1], 650, 85, "R6", "4.7 kΩ")
    s.supply(650, 85, "3V3")
    s.line(P, (690, P[1]))
    s.net(690, P[1], "GP2 · pin 4")
    s.text(560, 330, "U2 pin 8: 5V (VBUS, Pico pin 40)", 12, color=NOTE)
    s.text(560, 348, "U2 pin 4: GND.  C4 100 nF from", 12, color=NOTE)
    s.text(560, 366, "pin 8 to pin 4, close to U2.", 12, color=NOTE)
    s.text(560, 390, "Half B unused: pins 5 and 6", 12, color=NOTE)
    s.text(560, 408, "to GND, pin 7 open.", 12, color=NOTE)
    return s


# ---- the output stage: GP3 -> LOAD ---------------------------------------------------------
def output_stage():
    s = Sheet(800, 280)
    row = 120
    s.net(150, row, "GP3 · pin 5", right=False)
    s.resistor(150, row, 300, row, "R7", "3.3 kΩ")
    C = (340, row)
    s.line((300, row), C)
    s.dot(*C)
    s.resistor(C[0], C[1], C[0], 230, "R8", "1 kΩ", side=-1)
    s.gnd(C[0], 230)
    s.capacitor(C[0], row, 500, row, "C2", "1 µF")
    tip, sleeve = s.jack(620, row - 20, "J2", "LOAD out", facing="left")
    s.line((500, row), tip)
    s.line(sleeve, (580, sleeve[1]), (580, 230))
    s.gnd(580, 230)
    s.text(330, 262, "About 0.8 V peak to peak at J2. For about 1 V, use 2.2 kΩ for R7.",
           12, "middle", color=NOTE)
    return s


# ---- the microSD card and the button ---------------------------------------------------------
SD_ROWS = [("GP16 · pin 21", "DO (MISO)"), ("GP17 · pin 22", "CS"),
           ("GP18 · pin 24", "CLK (SCK)"), ("GP19 · pin 25", "DI (MOSI)"),
           ("3V3(OUT) · pin 36", "VCC (3.3 V)"), ("GND · pin 23", "GND")]


def sd_stage():
    """The card: six wires, and two pull-ups if the breakout has none."""
    s = Sheet(800, 360)
    s.box(560, 70, 200, 260, fill="#f1eefb", stroke="#5a3d9a")
    s.text(660, 58, "J3  microSD breakout", 13, "middle", weight="bold")
    for i, (pico, sd) in enumerate(SD_ROWS):
        y = 105 + 40 * i
        s.net(210, y, pico, right=False)
        if i == 0:                                 # DO hops over R10's lead
            s.line((210, y), (432, y))
            s.add('<path d="M 432 %g A 8 8 0 0 1 448 %g" fill="none" stroke="%s" '
                  'stroke-width="2"/>' % (y, y, WIRE))
            s.line((448, y), (560, y))
        else:
            s.line((210, y), (560, y))
        s.text(572, y + 4.5, sd, 12.5, "start", weight="bold")
    # R9 on DO, R10 on CS: up to 3V3
    s.dot(330, 105)
    s.line((330, 105), (330, 95))
    s.resistor(330, 95, 330, 30, "R9", "10 kΩ", side=-1)
    s.supply(330, 30, "3V3")
    s.dot(440, 145)
    s.line((440, 145), (440, 95))
    s.resistor(440, 95, 440, 30, "R10", "10 kΩ", side=1)
    s.supply(440, 30, "3V3")
    s.text(400, 352, "R9 and R10 only if the breakout has no pull-ups of its own.",
           12, "middle", color=NOTE)
    return s


def button_stage():
    s = Sheet(800, 120)
    s.net(150, 60, "GP15 · pin 20", right=False)
    s.switch(150, 60, 380, "SW1", "push button")
    s.line((380, 60), (440, 60), (440, 80))
    s.gnd(440, 80)
    s.text(500, 55, "The Pico's own pull-up holds GP15 high;", 12, color=NOTE)
    s.text(500, 73, "a press plays the jacktest sweep.", 12, color=NOTE)
    return s


# ---- the Pico, top view, with the pins XS-1 uses ------------------------------------------------
PICO_LEFT = ["GP0", "GP1", "GND", "GP2", "GP3", "GP4", "GP5", "GND", "GP6", "GP7",
             "GP8", "GP9", "GND", "GP10", "GP11", "GP12", "GP13", "GND", "GP14", "GP15"]
PICO_RIGHT = ["VBUS", "VSYS", "GND", "3V3_EN", "3V3(OUT)", "ADC_VREF", "GP28", "GND", "GP27",
              "GP26", "RUN", "GP22", "GND", "GP21", "GP20", "GP19", "GP18", "GND", "GP17", "GP16"]
USED = {"GP2": "SAVE in (U2 out)", "GP3": "LOAD out (R7)", "GP15": "button SW1",
        "GP16": "card DO", "GP17": "card CS", "GP18": "card CLK", "GP19": "card DI",
        "3V3(OUT)": "3.3 V: R1 R3 R6, card", "VBUS": "5 V: U2 pin 8"}


def pico():
    s = Sheet(800, 640)
    x0, y0, w, pitch = 300, 60, 200, 25
    s.box(x0, y0, w, 20 * pitch + 30, fill="#2f7d3b", stroke="#1d4f25", rx=10)
    s.box(x0 + w / 2 - 30, y0 - 18, 60, 30, fill="#cfd3d6", stroke="#7a8085", rx=4)
    s.text(x0 + w / 2, y0 - 26, "USB", 12, "middle", color=NOTE)
    s.text(x0 + w / 2, y0 + 20 * pitch + 55, "Raspberry Pi Pico (or Pico 2), top view",
           13, "middle", weight="bold")
    for i in range(20):
        y = y0 + 25 + i * pitch
        for side, name, num in ((0, PICO_LEFT[i], i + 1), (1, PICO_RIGHT[i], 40 - i)):
            px = x0 + 14 if side == 0 else x0 + w - 14
            used = name in USED or (name == "GND" and num in (3, 23, 38))
            color = HI if used else "#d9c27a"
            s.add('<circle cx="%g" cy="%g" r="7" fill="%s" stroke="#6b5a1e"/>' % (px, y, color))
            tx = px + 14 if side == 0 else px - 14
            s.text(tx, y + 4, "%d %s" % (num, name), 10.5, "start" if side == 0 else "end",
                   color="#fff")
            if name in USED or (name == "GND" and num in (3, 23, 38)):
                lab = USED.get(name, "ground: the card" if num == 23 else "ground")
                if side == 0:
                    s.line((x0, y), (x0 - 30, y), color=HI, width=1.5)
                    s.text(x0 - 36, y + 4, lab, 12, "end", color=HI, weight="bold")
                else:
                    s.line((x0 + w, y), (x0 + w + 30, y), color=HI, width=1.5)
                    s.text(x0 + w + 36, y + 4, lab, 12, "start", color=HI, weight="bold")
    return s


# ---- the overview ---------------------------------------------------------------------------
def overview():
    s = Sheet(800, 300)
    s.box(20, 70, 170, 150, fill="#eef3fb", stroke="#2b4c7e")
    s.text(105, 100, "Family BASIC", 14, "middle", weight="bold")
    s.text(105, 118, "keyboard", 14, "middle", weight="bold")
    s.text(105, 138, "(or a tape adapter)", 11.5, "middle", color=NOTE)
    s.text(150, 172, "SAVE", 12, "end", weight="bold")
    s.text(150, 205, "LOAD", 12, "end", weight="bold")
    s.box(270, 40, 380, 220, fill="#fbf3e9", stroke="#a0561b", dash="7,5")
    s.text(460, 30, "XS-1", 15, "middle", weight="bold")
    blocks = [(290, 140, "input", "C1 R1-R6 U2"), (290, 190, "output", "R7 R8 C2")]
    for x, y, a, b in blocks:
        s.box(x, y - 18, 120, 40, fill="#fff")
        s.text(x + 60, y, a, 12.5, "middle", weight="bold")
        s.text(x + 60, y + 15, b, 10.5, "middle", color=NOTE)
    s.box(450, 120, 90, 100, fill="#e9f4ec", stroke="#2f7d3b")
    s.text(495, 165, "Pico", 14, "middle", weight="bold")
    s.text(495, 183, "U1", 12, "middle", color=NOTE)
    s.box(565, 130, 75, 70, fill="#f1eefb", stroke="#5a3d9a")
    s.text(602, 162, "microSD", 12, "middle", weight="bold")
    s.text(602, 178, "J3", 11, "middle", color=NOTE)
    # wires
    s.line((190, 168), (290, 140), color="#2b4c7e", width=3)
    s.line((410, 140), (450, 150))
    s.line((450, 195), (410, 190))
    s.line((290, 190), (190, 201), color="#2b4c7e", width=3)
    s.line((540, 165), (565, 165))
    s.text(240, 145, "J1", 11, "middle", color=NOTE)
    s.text(240, 212, "J2", 11, "middle", color=NOTE)
    s.line((495, 220), (495, 285))
    s.text(505, 280, "USB: 5 V, serial", 11.5, "start", color=NOTE)
    s.text(705, 120, "2 audio cables,", 12, "middle", color=NOTE)
    s.text(705, 137, "nothing on the", 12, "middle", color=NOTE)
    s.text(705, 154, "console itself", 12, "middle", color=NOTE)
    return s


def full():
    """Everything on one sheet: the stages as above, side by side."""
    W, H = 1640, 1300
    parts = [
        (input_stage(), 20, 120, "1  Input: SAVE → GP2"),
        (output_stage(), 20, 650, "2  Output: GP3 → LOAD"),
        (button_stage(), 20, 980, "3  Button"),
        (sd_stage(), 820, 120, "4  microSD card"),
        (pico(), 820, 530, "5  The Pico's pins"),
    ]
    body = []
    for sh, x, y, title in parts:
        body.append('<text x="%d" y="%d" font-family="%s" font-size="20" font-weight="bold" '
                    'fill="%s">%s</text>' % (x + 10, y - 14, FONT, INK, title))
        body.append('<svg x="%d" y="%d" width="%d" height="%d" viewBox="0 0 %d %d">%s</svg>'
                    % (x, y, sh.w, sh.h, sh.w, sh.h, "".join(sh.out)))
    head = ('<text x="20" y="38" font-family="%s" font-size="28" font-weight="bold" fill="%s">'
            'XS-1 wiring</text><text x="20" y="66" font-family="%s" font-size="15" '
            'fill="%s">External storage for Ninten-dos 32 on the Family BASIC '
            'keyboard’s tape jacks · firmware 0.3 · part numbers as SPEC.md</text>'
            % (FONT, INK, FONT, NOTE))
    notes = [
        "Power: everything from the Pico’s USB. 3V3 = Pico pin 36, 5V = VBUS (pin 40), GND = any Pico GND pin.",
        "U2 (LM393) runs from 5 V; its output is pulled up to 3.3 V only (R6), so the Pico never sees 5 V.",
        "Jacks: tip = signal, sleeve = ground. Keyboard SAVE → J1, J2 → keyboard LOAD.",
    ]
    for i, n in enumerate(notes):
        head += ('<text x="20" y="%d" font-family="%s" font-size="15" fill="%s">%s</text>'
                 % (1180 + 26 * i, FONT, NOTE, n))
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d">'
            '<rect width="%d" height="%d" fill="#fff"/>' % (W, H, W, H, W, H)
            + head + "".join(body) + "</svg>")


# ---- the Pico and a 6-pin microSD module, as they look ------------------------------------------
# Wire colours, and the module's pins as most 6-pin 3.3 V modules print them
CARD_WIRES = [
    # module pin, also called, Pico pin, GPIO, colour, colour name
    ("GND", "", 23, "GND", "#222222", "black"),
    ("VCC", "3V3", 36, "3V3(OUT)", "#d62828", "red"),
    ("MISO", "DO", 21, "GP16", "#2a9d3f", "green"),
    ("MOSI", "DI", 25, "GP19", "#2f6fd6", "blue"),
    ("SCK", "CLK", 24, "GP18", "#e0a800", "yellow"),
    ("CS", "SS", 22, "GP17", "#e4720c", "orange"),
]


def pico_card():
    s = Sheet(1100, 980)
    # the Pico, USB-C at the top
    x0, y0, w, pitch = 120, 90, 230, 26
    s.box(x0, y0, w, 20 * pitch + 40, fill="#2f7d3b", stroke="#1d4f25", rx=12)
    s.box(x0 + w / 2 - 34, y0 - 22, 68, 34, fill="#cfd3d6", stroke="#7a8085", rx=8)
    s.text(x0 + w / 2, y0 - 30, "USB-C", 13, "middle", color=NOTE, weight="bold")
    s.box(x0 + w / 2 - 22, y0 + 200, 44, 44, fill="#222", stroke="#111", rx=3)
    s.text(x0 + w / 2, y0 + 270, "RP2040", 11, "middle", color="#cfe8d4")
    s.box(x0 + w / 2 - 6, y0 + 84, 22, 20, fill="#eee", stroke="#999", rx=3)   # BOOTSEL
    used = {c[2]: c for c in CARD_WIRES}
    pad = {}
    for i in range(20):
        y = y0 + 30 + i * pitch
        for side, name, num in ((0, PICO_LEFT[i], i + 1), (1, PICO_RIGHT[i], 40 - i)):
            px = x0 + 16 if side == 0 else x0 + w - 16
            c = used.get(num)
            fill = c[4] if c else "#d9c27a"
            s.add('<circle cx="%g" cy="%g" r="8" fill="%s" stroke="#6b5a1e" stroke-width="1.5"/>'
                  % (px, y, fill))
            if c:
                s.add('<circle cx="%g" cy="%g" r="12" fill="none" stroke="%s" stroke-width="3"/>'
                      % (px, y, c[4]))
            tx = px + 16 if side == 0 else px - 16
            s.text(tx, y + 4, "%d %s" % (num, name), 11, "start" if side == 0 else "end",
                   color="#fff", weight="bold" if c else "normal")
            pad[num] = (px, y)
    s.text(x0 + w / 2, y0 + 20 * pitch + 70, "Raspberry Pi Pico (USB-C), top view", 14,
           "middle", weight="bold")
    s.text(x0 + w / 2, y0 + 20 * pitch + 90, "pin 1 top left, pin 40 top right;", 12,
           "middle", color=NOTE)
    s.text(x0 + w / 2, y0 + 20 * pitch + 107, "the small white button is BOOTSEL", 12,
           "middle", color=NOTE)
    # 5 V pins next to 3V3: a warning
    s.text(x0 + w + 30, pad[40][1] + 4, "← 40 VBUS and 39 VSYS are 5 V:", 12.5,
           "start", color=HI, weight="bold")
    s.text(x0 + w + 46, pad[40][1] + 22, "the card's VCC never goes here", 12.5, "start",
           color=HI, weight="bold")
    # the card module, its 6 pins on the left
    mx, my, mw, mh = 790, 300, 230, 300
    s.box(mx, my, mw, mh, fill="#1f4e9c", stroke="#123468", rx=8)
    s.box(mx + 70, my + 30, 140, 150, fill="#b8bec4", stroke="#6c737a", rx=6)
    s.text(mx + 140, my + 110, "microSD", 14, "middle", color="#333", weight="bold")
    s.text(mx + 140, my + 128, "slot", 12, "middle", color="#333")
    s.text(mx + 140, my + mh + 24, "microSD module (3.3 V, 6 pins)", 14, "middle",
           weight="bold")
    s.text(mx + 140, my + mh + 44, "pins in the order printed on most of these;", 12,
           "middle", color=NOTE)
    s.text(mx + 140, my + mh + 61, "yours may differ: go by the printed names", 12,
           "middle", color=HI, weight="bold")
    pin = {}
    for i, c in enumerate(CARD_WIRES):
        y = my + 40 + i * 44
        s.line((mx - 34, y), (mx, y), color="#999", width=5)
        s.add('<rect x="%g" y="%g" width="10" height="14" fill="#222"/>' % (mx - 6, y - 7))
        s.text(mx + 14, y + 5, c[0], 13.5, "start", color="#fff", weight="bold")
        pin[c[0]] = (mx - 34, y)
    # the wires
    for c in CARD_WIRES:
        (ax, ay), (bx, by) = pad[c[2]], pin[c[0]]
        d = "M %g %g C %g %g, %g %g, %g %g" % (ax, ay, ax + 260, ay, bx - 220, by, bx, by)
        s.add('<path d="%s" fill="none" stroke="#fff" stroke-width="9" stroke-linecap="round"/>'
              % d)
        s.add('<path d="%s" fill="none" stroke="%s" stroke-width="5" stroke-linecap="round"/>'
              % (d, c[4]))
    # the table
    ty = 760
    s.text(120, ty - 22, "Wire", 13.5, weight="bold")
    s.text(230, ty - 22, "Module pin", 13.5, weight="bold")
    s.text(420, ty - 22, "Pico pin", 13.5, weight="bold")
    s.text(560, ty - 22, "GPIO", 13.5, weight="bold")
    s.line((120, ty - 14), (980, ty - 14), color="#bbb", width=1)
    for i, c in enumerate(CARD_WIRES):
        y = ty + 8 + i * 30
        s.add('<rect x="120" y="%g" width="34" height="10" rx="5" fill="%s"/>' % (y - 9, c[4]))
        s.text(162, y, c[5], 13)
        s.text(230, y, c[0] + (" (or %s)" % c[1] if c[1] else ""), 13, weight="bold")
        s.text(420, y, "pin %d" % c[2], 13)
        s.text(560, y, c[3], 13)
    s.text(680, ty + 8, "Power off (USB unplugged) while you wire it.", 12.5, color=NOTE)
    s.text(680, ty + 30, "VCC is 3.3 V only: pin 36, 3V3(OUT).", 12.5, color=HI, weight="bold")
    s.text(680, ty + 52, "Any Pico GND works; pin 23 is the nearest.", 12.5, color=NOTE)
    s.text(680, ty + 74, "Keep the wires short: 10 cm (4 in) or less.", 12.5, color=NOTE)
    s.text(680, ty + 96, "Card: FAT32, 32 GB or smaller.", 12.5, color=NOTE)
    s.text(40, 40, "Connecting the microSD module to the Pico", 24, weight="bold")
    return s
