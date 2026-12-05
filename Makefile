# Ninten-dos 32 build (from NESOS v1.7) -- requires cc65 (ca65/ld65) and python3
AS      = ca65
LD      = ld65
PYTHON  = python3

ROM     = build/nesos.nes
SRCS    = $(wildcard src/*.s) src/nesos.inc

all: $(ROM)

build/font.chr: tools/mkfont.py
	@mkdir -p build
	$(PYTHON) $< $@

build/diag.inc: tools/mkdiag.py diag/nesdiag.nes
	@mkdir -p build
	$(PYTHON) $< diag/nesdiag.nes $@

build/link.inc: tools/gen_link.py
	@mkdir -p build
	$(PYTHON) $< $@

# The beta build number: one more for every beta build (see README)
BUILD   := $(shell cat BUILD)
DIST    := ninten-dos32-build$(BUILD).nes

DEPS    = BUILD $(SRCS) src/nesp/nesp.inc src/nesp/nesp_proto.inc build/link.inc build/dis.inc build/font.chr build/diag.inc diag/nesdiag.nes

# Two passes: where C:\SYSTEM's files are in the ROM is worked out from the
# first build (with none), and goes at the end of bank 5 (FARGEN), so the
# second build has the same layout.  "make test" checks they come out the same.
build/p1/romfiles.inc: tools/gen_romfiles.py
	@mkdir -p build/p1
	$(PYTHON) $< --zero $@

build/dis.inc: tools/gen_dis.py
	@mkdir -p build
	$(PYTHON) $< $@

build/p1/main.o: $(DEPS) build/p1/romfiles.inc
	$(AS) -D BUILD=$(BUILD) -I src -I src/nesp -I build/p1 -I build -I . -g -o $@ src/main.s

build/p1/nesos.nes: build/p1/main.o cfg/nesos.cfg
	$(LD) -C cfg/nesos.cfg -o $@ --dbgfile build/p1/nesos.dbg -Ln build/p1/nesos.lbl -m build/p1/nesos.map build/p1/main.o
	$(PYTHON) tools/dupbank.py $@ build/p1/nesos.map

build/p2/romfiles.inc: build/p1/nesos.nes tools/gen_romfiles.py
	@mkdir -p build/p2
	$(PYTHON) tools/gen_romfiles.py build/p1/nesos.dbg build/p1/nesos.lbl $@

build/main.o: $(DEPS) build/p2/romfiles.inc
	$(AS) -D BUILD=$(BUILD) -I src -I src/nesp -I build/p2 -I build -I . -g -o $@ src/main.s -l build/nesos.lst

$(ROM): build/main.o cfg/nesos.cfg
	$(LD) -C cfg/nesos.cfg -o $@ --dbgfile build/nesos.dbg -m build/nesos.map -Ln build/nesos.lbl build/main.o
	$(PYTHON) tools/dupbank.py $@ build/nesos.map

test: $(ROM)
	$(PYTHON) tools/check_v17.py $(ROM) tests/ref/nesos-v1.7.nes
	$(PYTHON) tools/check_ovl.py build/nesos.dbg
	$(PYTHON) tools/gen_romfiles.py build/nesos.dbg build/nesos.lbl --check build/p2/romfiles.inc
	$(PYTHON) tests/nav_test.py
	$(PYTHON) tests/prog_test.py
	$(PYTHON) tests/nesp_test.py
	$(PYTHON) tests/setup_test.py
	$(PYTHON) tests/famikey_test.py
	$(PYTHON) tests/xs_test.py
	$(PYTHON) tests/xs_shell_test.py
	$(PYTHON) tests/drive_d_test.py
	$(PYTHON) tests/memsize_test.py
	$(PYTHON) tests/mmc1_boot.py
	$(PYTHON) tests/test_nesos.py

clean:
	rm -rf build

.PHONY: all test clean dist

# The ROM as it goes on the beta branch: ninten-dos32-buildN.nes, in place of
# the build before it
dist: $(ROM)
	rm -f ninten-dos32-build*.nes ninten-dos32.nes
	cp $(ROM) $(DIST)
	@$(PYTHON) -c "import zlib,hashlib,sys; d=open(sys.argv[1],'rb').read(); print(sys.argv[1], len(d), 'CRC32 %08X' % zlib.crc32(d), 'SHA-1', hashlib.sha1(d).hexdigest())" $(DIST)
