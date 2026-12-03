# Host tests for the XSP code the board runs: make -C test
CC ?= cc
test_xsp: test_xsp.c ../xsp.c ../xsp.h
	$(CC) -O2 -Wall -Wextra -o $@ test_xsp.c ../xsp.c -lm
	./$@
clean:
	rm -f test_xsp
.PHONY: clean
