// Types on the emulated Family BASIC keyboard (family-basic/emulator/fbkeyboard.js)
// into NESOS running in jsnes, and checks the shell's output.
// usage: node tests/famikey_input.js build/nesos.nes     (npm install jsnes@1.2.1)
const fs = require('fs'), path = require('path');
const jsnes = require('jsnes');
const FamilyKeyboard = require(path.resolve(__dirname, '..', 'family-basic', 'emulator', 'fbkeyboard.js'));

const nes = new jsnes.NES({ onFrame() {}, onAudioSample() {}, emulateSound: false });
nes.loadROM(fs.readFileSync(process.argv[2]).toString('binary'));
const kb = new FamilyKeyboard();
kb.attach(nes);
kb.letterShift = true;                    // NESOS types lowercase unless SHIFT is held
const run = n => { for (let i = 0; i < n; i++) { kb.tick(); nes.frame(); } };
const type = s => { for (const ch of s) { kb.press('t', ch === '\n' ? ['RETURN'] : kb.keysForEvent({ key: ch, code: '' }), { chr: true }); run(3); kb.release('t'); run(ch === '\n' ? 20 : 3); } };
const screen = () => { const m = nes.cpu.mem, out = [];       // nametable shadow at $6000, 32x30
  for (let y = 0; y < 30; y++) { let s = ''; for (let x = 0; x < 32; x++) { const c = m[0x6000 + y * 32 + x]; s += c >= 0x20 && c < 0x7F ? String.fromCharCode(c) : ' '; } out.push(s.trimEnd()); }
  return out.join('\n'); };

let fails = 0;
const expect = (name, cond) => { console.log((cond ? 'PASS ' : 'FAIL ') + name); if (!cond) fails++; };
run(240);
type('echo Hi, World! (1+2*3=7) > note\n'); run(30);
type('cat note\n'); run(60);
const s = screen();
expect('lowercase command typed', s.includes('> cat note'));
expect('capitals and SHIFT symbols reach the file', s.includes('Hi, World! (1+2*3=7)'));
type('ecj'); kb.press('d', ['DEL']); run(4); kb.release('d'); run(4); type('ho ok\n'); run(40);
expect('DEL is backspace ("ecj" DEL "ho ok" runs echo)', /^ ?ok$/m.test(screen()) && !screen().includes('unknown command'));
console.log(screen().split('\n').filter(l => l.trim()).slice(-8).join('\n'));
process.exit(fails ? 1 : 0);
