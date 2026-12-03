# tune for Ninten-dos 32: "make" builds tune.nxe.
# Needs cc65 (ca65, ld65) and Python 3.

tune.nxe: tune.s sdk/sys.inc sdk/nxe.cfg tools/mknxe.py
	python3 tools/mknxe.py -I sdk tune.s $@

clean:
	rm -f tune.nxe

.PHONY: clean
