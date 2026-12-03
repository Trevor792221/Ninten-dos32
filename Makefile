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

build/main.o: $(SRCS) src/nesp/nesp.inc src/nesp/nesp_proto.inc build/link.inc build/font.chr build/diag.inc diag/nesdiag.nes
	$(AS) -I src -I src/nesp -I build -I . -g -o $@ src/main.s -l build/nesos.lst

$(ROM): build/main.o cfg/nesos.cfg
	$(LD) -C cfg/nesos.cfg -o $@ --dbgfile build/nesos.dbg -m build/nesos.map -Ln build/nesos.lbl build/main.o

test: $(ROM)
	$(PYTHON) tools/check_v17.py $(ROM) tests/ref/nesos-v1.7.nes
	$(PYTHON) tests/nesp_test.py
	$(PYTHON) tests/famikey_test.py
	$(PYTHON) tests/test_nesos.py

clean:
	rm -rf build

.PHONY: all test clean
