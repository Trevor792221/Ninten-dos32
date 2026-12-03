# guess for Ninten-dos 32: "make" builds guess.nxe.
# Needs cc65 (ca65, ld65) and Python 3.

guess.nxe: guess.s sdk/sys.inc sdk/nxe.cfg tools/mknxe.py
	python3 tools/mknxe.py --fg -I sdk guess.s $@

clean:
	rm -f guess.nxe

.PHONY: clean
