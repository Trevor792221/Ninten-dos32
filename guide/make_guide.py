#!/usr/bin/env python3
"""Make XS-1's wiring guide (../downloads/XS-1-wiring-guide.pdf) and its
one-sheet schematic (../wiring.svg, and ../wiring.png for web pages).

    python3 guide/make_guide.py

Needs Google Chrome or Chromium (headless: it prints the PDF and draws the
PNG, so both use the same fonts).  The schematics are drawn in schematics.py.
"""
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import schematics as S  # noqa: E402

FIRMWARE = "0.3"


def fig(sheet, width="100%"):
    return ('<div class="fig">%s</div>'
            % sheet.svg('style="width:%s;height:auto" role="img"' % width))


PARTS = [
    ("1", "U1", "Raspberry Pi Pico (RP2040) or Pico 2, with header pins", "Pico W works too, but its LED isn't on a pin, so XS-1 has no LED on it"),
    ("1", "U2", "LM393 dual comparator, 8-pin DIP", "and an 8-pin DIP socket"),
    ("2", "J1, J2", "3.5 mm mono jack, PCB or panel mount", "or two cables wired straight to the board"),
    ("1", "J3", "microSD breakout board (SPI)", "one that runs at 3.3 V; see step 5"),
    ("3", "C1, C2, C3", "1 \u00b5F capacitor, ceramic or film", "not electrolytic: the signal swings both ways"),
    ("1", "C4", "100 nF ceramic capacitor", "U2's supply"),
    ("4", "R1\u2013R4", "100 k\u03a9 resistor", ""),
    ("1", "R5", "1 M\u03a9 resistor", "2.2 M\u03a9 if the keyboard's SAVE signal turns out weak"),
    ("1", "R6", "4.7 k\u03a9 resistor", ""),
    ("1", "R7", "3.3 k\u03a9 resistor", "2.2 k\u03a9 for a stronger LOAD signal"),
    ("1", "R8", "1 k\u03a9 resistor", ""),
    ("2", "R9, R10", "10 k\u03a9 resistor", "only if the microSD breakout has no pull-ups"),
    ("1", "SW1", "push button, normally open", ""),
    ("2", "", "3.5 mm mono plug to plug cable", "keyboard to XS-1"),
    ("1", "", "perfboard, about 7 \u00d7 9 cm", ""),
    ("1", "", "microSD card, formatted FAT32", "any size; 32 GB or less formats FAT32 most easily"),
    ("1", "", "USB cable, and a phone charger or a computer", "power, and the serial port"),
]

CSS = """
@page { size: Letter; margin: 0.6in 0.65in 0.7in 0.65in; }
* { box-sizing: border-box; }
body { font-family: 'DejaVu Sans', Arial, sans-serif; font-size: 10.5pt; line-height: 1.45;
       color: #1b1b1b; margin: 0; }
h1 { font-size: 26pt; margin: 0 0 2pt 0; letter-spacing: -0.5pt; }
h2 { font-size: 15pt; margin: 18pt 0 6pt 0; padding-bottom: 3pt; border-bottom: 2px solid #a0561b;
     break-after: avoid; }
h3 { font-size: 11.5pt; margin: 12pt 0 4pt 0; break-after: avoid; }
p { margin: 4pt 0 6pt 0; }
.sub { font-size: 12pt; color: #555; margin-bottom: 14pt; }
.meta { font-size: 9.5pt; color: #777; }
.fig { margin: 8pt 0 10pt 0; break-inside: avoid; text-align: center; }
.page { break-before: page; }
table { border-collapse: collapse; width: 100%; margin: 6pt 0 10pt 0; font-size: 9.5pt;
        break-inside: avoid; }
th, td { text-align: left; vertical-align: top; padding: 3.5pt 6pt; border-bottom: 1px solid #ddd; }
th { background: #f3eee6; font-weight: bold; }
td.n { width: 28pt; text-align: right; }
ol, ul { margin: 4pt 0 8pt 0; padding-left: 18pt; }
li { margin: 2.5pt 0; }
code { font-family: 'DejaVu Sans Mono', monospace; font-size: 9.3pt; background: #f3f1ec;
       padding: 0 2pt; border-radius: 2pt; }
.box { border: 1.5px solid #a0561b; background: #fbf3e9; border-radius: 6pt; padding: 7pt 10pt;
       margin: 8pt 0 10pt 0; break-inside: avoid; }
.warn { border-color: #c0392b; background: #fdf0ee; }
.check { border-color: #2f7d3b; background: #eef7f0; }
.box b.t { display: block; margin-bottom: 2pt; }
.two { display: flex; gap: 14pt; }
.two > div { flex: 1; }
@page land { size: Letter landscape; margin: 0.4in; }
.landscape { page: land; break-before: page; }
.landscape svg { width: 100%; height: auto; max-height: 7.6in; }
"""


def html():
    parts = "".join(
        "<tr><td class='n'>%s</td><td><b>%s</b></td><td>%s</td><td>%s</td></tr>" % p
        for p in PARTS)
    pins = "".join(
        "<tr><td>%s</td><td>%s</td></tr>" % r for r in [
            ("4 (GP2)", "SAVE in: U2 pin 1, with R6"),
            ("5 (GP3)", "LOAD out: R7"),
            ("20 (GP15)", "button SW1 (other side to ground)"),
            ("21 (GP16)", "card DO (MISO)"),
            ("22 (GP17)", "card CS"),
            ("24 (GP18)", "card CLK (SCK)"),
            ("25 (GP19)", "card DI (MOSI)"),
            ("36 (3V3 OUT)", "3.3 V: R1, R3, R6, the card's VCC (R9, R10)"),
            ("40 (VBUS)", "5 V from USB: U2 pin 8"),
            ("23", "ground: the card's GND"),
            ("3, 38 (or any GND)", "ground: the rest"),
        ])
    full = S.full()
    return """<!DOCTYPE html><html><head><meta charset="utf-8">
<title>XS-1 wiring guide</title><style>%(css)s</style></head><body>

<h1>XS-1 wiring guide</h1>
<div class="sub">External storage for Ninten-dos 32, on the Family BASIC keyboard's tape jacks</div>
<div class="meta">Firmware %(fw)s &middot; December 2026 &middot; the protocol and the reasons for each
part are in SPEC.md, on the repo's <code>hardware/external-storage</code> branch</div>

%(overview)s

<p><b>XS-1</b> is a small board with a Raspberry Pi Pico and a microSD card. It plugs into the
keyboard's data recorder jacks with two audio cables, where a tape recorder would go: nothing
is wired to the console itself. Ninten-dos 32 sends it requests as a tone on the keyboard's
<b>SAVE</b> jack, and XS-1 answers into the <b>LOAD</b> jack. On the console its card is drive
<code>D:\\</code>, and <code>jacktest</code> and <code>xs</code> test the link.</p>

<p>The board has three small parts around the Pico:</p>
<ul>
<li><b>Input:</b> the keyboard's SAVE signal is a small, AC-coupled audio tone. A comparator
(U2) turns it into clean 3.3 V edges for the Pico.</li>
<li><b>Output:</b> the Pico's 3.3 V edges are divided down to about the level of a phone's
headphone output for the keyboard's LOAD input.</li>
<li><b>The card:</b> a microSD breakout on the Pico's SPI pins.</li>
</ul>

<div class="box warn"><b class="t">Before you start</b>
This design hasn't been built and tried on real hardware yet. The firmware builds and its
code is tested, but the circuit values come from the spec, not from a working board. Build it
one stage at a time and do each stage's check before going on.</div>

<h3>Tools</h3>
<p>A soldering iron and solder, a multimeter, wire cutters and strippers, and thin hookup
wire (solid core, 22&ndash;26 AWG, a few colours). A computer for flashing the firmware and
for its serial port.</p>

<h2 class="page">Parts</h2>
<table><tr><th>Qty</th><th>Ref</th><th>Part</th><th>Notes</th></tr>%(parts)s</table>

<p>U2 could also be an MCP6561 (3.3 V, push-pull output, SOT-23) on an adapter board: power it
from 3.3 V instead of 5 V and leave R6 out. The LM393 is here because it's a through-hole part
that goes straight onto perfboard.</p>

<h2 class="page">The Pico's pins</h2>
%(pico)s
<p>Pin numbers count round the board: 1&ndash;20 down the left side with the USB socket at the
top, 21&ndash;40 up the right side. Pin 1 has a square pad.</p>

<h2 class="page">Step 1: power and the Pico</h2>
<table><tr><th>Pico pin</th><th>Goes to</th></tr>%(pins)s</table>
<ol>
<li>Solder header pins to the Pico, or put socket strips on the perfboard so it can come out.
Place it near one edge with the USB socket facing out.</li>
<li>Run three rails along the board: <b>GND</b> from pin 38 (and pin 3), <b>3V3</b> from pin 36,
and <b>5V</b> from pin 40 (VBUS).</li>
<li>Everything is powered from the Pico's USB socket. Don't power the board any other way.</li>
</ol>
<div class="box warn"><b class="t">5 V never goes to a Pico pin except VBUS</b>
The Pico's GPIO pins take 3.3 V at most. U2 runs from 5 V, but its output is open-collector and
is only ever pulled up to 3.3 V by R6. Never connect U2 pin 1 to 5 V.</div>

<h2 class="page">Step 2: the input (SAVE &rarr; GP2)</h2>
%(input)s
<ol>
<li>Fit the DIP-8 socket for U2. Pin 1 is at the notch, marked with a dot. Wire pin 8 to 5V,
pin 4 to GND, and C4 (100 nF) from pin 8 to pin 4, as close to the socket as you can.</li>
<li>U2's second comparator is not used: wire pins 5 and 6 to GND and leave pin 7 open.</li>
<li><b>Bias:</b> R1 from 3V3 and R2 to GND, joined at pin 3 (+). That holds pin 3 at 1.65 V.</li>
<li><b>Reference:</b> R3 from 3V3 and R4 to GND, joined at pin 2 (&minus;), with C3 from pin 2 to
GND. That holds pin 2 at a steady 1.65 V.</li>
<li><b>Signal:</b> J1's tip through C1 to pin 3. J1's sleeve to GND.</li>
<li><b>Hysteresis:</b> R5 from pin 3 to pin 1.</li>
<li><b>Output:</b> R6 from pin 1 to 3V3, and a wire from pin 1 to Pico pin 4 (GP2).</li>
</ol>
<div class="box check"><b class="t">Check, with USB plugged in and U2 in its socket</b>
Pin 8 to GND: about 5 V. Pins 2 and 3 to GND: about 1.65 V each. Pin 1 to GND: either about
0 V or about 3.3 V, and never more than 3.3 V. With nothing plugged into J1 it may sit at
either.</div>

<h2 class="page">Step 3: the output (GP3 &rarr; LOAD)</h2>
%(output)s
<ol>
<li>R7 from Pico pin 5 (GP3) to a junction; R8 from that junction to GND.</li>
<li>C2 from the junction to J2's tip. J2's sleeve to GND.</li>
</ol>
<div class="box check"><b class="t">Check</b>
With USB unplugged, measure the resistance from Pico pin 5 to GND: about 4.3 k&Omega;
(R7 + R8). From J2's tip to GND: open (C2 blocks it).</div>

<h2>Step 4: the button</h2>
%(button)s
<p>SW1 from Pico pin 20 (GP15) to GND. The firmware turns on the Pico's own pull-up, so no
resistor is needed. Pressing it plays the jacktest tone sweep into LOAD.</p>

<h2 class="page">Step 5: the microSD card</h2>
%(card)s
<ol>
<li><b>Headers:</b> solder a row of header pins to the Pico (the right-hand row at least:
pins 21&ndash;40), so jumper wires can plug on. If the module's 6-pin header came loose in the
bag, solder that on too.</li>
<li><b>Six wires</b>, with the USB unplugged, as in the picture. Match the module's pins by the
<b>names printed next to them</b>, not by their order: modules differ. MISO is also called DO,
MOSI is DI, SCK is CLK, CS is SS.</li>
<li><b>VCC goes to pin 36</b> (3V3 OUT), nowhere else. Pins 39 and 40, just above it, carry
5 V. The small 3.3 V modules (no regulator on them) must have 3.3 V only. A bigger module
with a 5 V regulator and a level-shifter chip goes on pin 40 (VBUS) instead.</li>
<li><b>Pull-ups:</b> the small 3.3 V modules have them already (the little resistors next to
the pins). Add R9 and R10 (10 k&Omega; from DO and CS to 3V3) only if yours has none.</li>
<li>Keep the wires short: 10 cm (4 in) or less. The card runs at 12.5 MHz.</li>
</ol>
<p>The same wiring as a schematic is on the full schematic page (section 4).</p>

<h3>The card</h3>
<p>Format it <b>FAT32</b> (or FAT16) on a computer. XS-1 makes a folder called <code>ND32</code>
the first time it sees the card, and only uses that folder. Copy programs into it with names
that fit 8.3 (<code>GAME.NXE</code>; lower case is fine). A text file
<code>ND32/XS1.CFG</code> containing <code>maxprofile=0</code> keeps XS-1 at the slower,
proven timing.</p>

<div class="landscape">%(full)s</div>

<h2 class="page">Before you power it</h2>
<ol>
<li>With USB unplugged, check for shorts: 5V to GND, 3V3 to GND and 5V to 3V3 should all read
well above 1 k&Omega; (not a beep).</li>
<li>Check U2 is the right way round: the notch points the way you planned, pin 8 on 5V.</li>
<li>Check nothing but U2 pin 8 (and the card, if it's a 5 V breakout) is on 5V.</li>
</ol>

<h2>Flash the firmware</h2>
<ol>
<li>Download <b>xs1-%(fw)s-pico.uf2</b> (or <b>xs1-%(fw)s-pico2.uf2</b> for a Pico 2) from the
front page of the repo's <code>hardware/external-storage</code> branch.</li>
<li>Hold the Pico's <b>BOOTSEL</b> button while plugging it into the computer. It shows up as a
drive called RPI-RP2 (RP2350 on a Pico 2).</li>
<li>Copy the .uf2 file onto that drive. The Pico restarts with the firmware.</li>
<li>Open its USB serial port in a terminal: PuTTY or Tera Term on Windows, <code>screen</code>
on a Mac or Linux. The speed setting doesn't matter. Type <code>help</code> and press Enter.</li>
</ol>

<h2>First tests</h2>
<h3>On the bench, no console</h3>
<ol>
<li><code>card</code> says the card is mounted and how much is free; <code>ls</code> lists
<code>ND32</code>.</li>
<li><b>Loopback:</b> plug a 3.5 mm cable from J2 (LOAD out) into J1 (SAVE in) and type
<code>loop 100</code>. That sends 100 packets each way through both stages. Both lines should
say 100/100 good. Don't connect GP3 straight to GP2 with a wire on a built board: GP2 is
driven by U2.</li>
</ol>

<h3>On the console</h3>
<p>Plug the keyboard's <b>SAVE</b> jack into <b>J1</b> and <b>J2</b> into the keyboard's
<b>LOAD</b> jack (or your tape adapter's). XS-1 keeps its USB power from a charger or the
computer. Then, with Ninten-dos 32 build 18 or later:</p>
<ol>
<li><code>jacktest</code>: XS-1 plays tones, the console times them. Each line should say
<code>ok</code>.</li>
<li><code>jacktest out</code>: the console plays tones on SAVE, XS-1 times them and sends the
results back.</li>
<li><code>xs</code>: XS-1's firmware version, <code>card in</code> and the free space.</li>
<li><code>xs speed</code> and <code>xs echo</code>: blocks of 512 bytes each way, with bytes a
second.</li>
<li><code>dir D:\\</code>: the files in the card's ND32 folder.</li>
</ol>

<h2>If it doesn't work</h2>
<table><tr><th>What happens</th><th>What to check</th></tr>
<tr><td><code>xs</code> says <code>no XS-1</code></td><td>The cables the right way round
(keyboard SAVE &rarr; J1, J2 &rarr; keyboard LOAD). The firmware running: <code>help</code> on the
serial port. On the serial port, <code>raw</code> then <code>xs</code> on the console: if
nothing appears, the SAVE signal isn't reaching GP2 (step 2's check); if halves appear, try R7
= 2.2 k&Omega; for a stronger LOAD signal.</td></tr>
<tr><td><code>jacktest out</code> or <code>measure</code> hear nothing</td><td>The SAVE signal may
be too small for R5's hysteresis: try R5 = 2.2 M&Omega;. Check C1 and J1's wiring.</td></tr>
<tr><td><code>loop</code> loses packets</td><td>R7/R8 and C2, R1&ndash;R6 and C1/C3 values; a
loose ground.</td></tr>
<tr><td><code>xs speed</code> loses blocks in profile 1</td><td>Use profile 0: <code>xs profile
0</code>, or put <code>maxprofile=0</code> in <code>ND32/XS1.CFG</code>. Then <code>xs stats</code>
shows where XS-1 lost what it lost.</td></tr>
<tr><td><code>card</code> says no card</td><td>FAT32 or FAT16, not exFAT. The six card wires and
3.3 V at its VCC. R9/R10 if the breakout has no pull-ups. Shorter wires.</td></tr>
<tr><td>The LED stays on</td><td>A file is open for writing. It goes out once the console closes
the file; wait for that before pulling the card or the power.</td></tr>
</table>

</body></html>""" % dict(
        css=CSS, fw=FIRMWARE, overview=fig(S.overview()), parts=parts, pins=pins,
        pico=fig(S.pico(), "100%"), input=fig(S.input_stage()), output=fig(S.output_stage()),
        button=fig(S.button_stage()), card=fig(S.pico_card(), "92%"),
        full=full.replace('width="1640" height="1300"', 'style="width:100%;height:auto"'))


def chrome():
    for c in ("google-chrome", "chromium", "chromium-browser"):
        if shutil.which(c):
            return c
    sys.exit("make_guide.py needs Google Chrome or Chromium to print the PDF")


def main():
    os.makedirs(os.path.join(ROOT, "downloads"), exist_ok=True)
    with open(os.path.join(ROOT, "wiring.svg"), "w") as f:
        f.write(S.full())
    src = os.path.join(HERE, "wiring-guide.html")
    with open(src, "w") as f:
        f.write(html())
    pdf = os.path.join(ROOT, "downloads", "XS-1-wiring-guide.pdf")
    subprocess.run([chrome(), "--headless", "--no-sandbox", "--disable-gpu",
                    "--no-pdf-header-footer", "--print-to-pdf=" + pdf, "file://" + src],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    # pictures for web pages, 1.5 x their size
    png(os.path.join(ROOT, "wiring.svg"), 1640, 1300, os.path.join(ROOT, "wiring.png"))
    card = S.pico_card()
    card_svg = os.path.join(HERE, "card.svg")
    with open(card_svg, "w") as f:
        f.write(card.svg('width="%d" height="%d"' % (card.w, card.h)))
    png(card_svg, card.w, card.h, os.path.join(ROOT, "downloads", "XS-1-card-wiring.png"))
    os.remove(card_svg)
    print("wrote", pdf, ", wiring.svg, wiring.png and downloads/XS-1-card-wiring.png")


def png(svg, w, h, out):
    """An SVG as a PNG, 1.5 x its size, drawn by Chrome (the PDF's fonts)."""
    page = os.path.join(HERE, "png.html")
    with open(page, "w") as f:
        f.write('<!DOCTYPE html><html><body style="margin:0;background:#fff">'
                '<img src="file://%s" style="display:block;width:%dpx;height:%dpx">'
                '</body></html>' % (svg, w, h))
    subprocess.run([chrome(), "--headless", "--no-sandbox", "--disable-gpu",
                    "--hide-scrollbars", "--force-device-scale-factor=1.5",
                    "--window-size=%d,%d" % (w, h), "--screenshot=" + out, "file://" + page],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    os.remove(page)


if __name__ == "__main__":
    main()
