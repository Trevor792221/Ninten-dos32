# ball for Ninten-dos 32: "make" builds ball.nxe.
# Needs cc65 (ca65, ld65) and Python 3.

ball.nxe: ball.s sdk/sys.inc sdk/nxe.cfg tools/mknxe.py
	python3 tools/mknxe.py -I sdk ball.s $@

clean:
	rm -f ball.nxe

.PHONY: clean
