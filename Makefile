# count for Ninten-dos 32: "make" builds count.nxe.
# Needs cc65 (ca65, ld65) and Python 3.

count.nxe: count.s sdk/sys.inc sdk/nxe.cfg tools/mknxe.py
	python3 tools/mknxe.py -I sdk count.s $@

clean:
	rm -f count.nxe

.PHONY: clean
