# spin for Ninten-dos 32: "make" builds spin.nxe.
# Needs cc65 (ca65, ld65) and Python 3.

spin.nxe: spin.s sdk/sys.inc sdk/nxe.cfg tools/mknxe.py
	python3 tools/mknxe.py -I sdk spin.s $@

clean:
	rm -f spin.nxe

.PHONY: clean
