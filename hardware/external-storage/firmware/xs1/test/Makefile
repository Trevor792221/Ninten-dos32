# Host tests: make -C test
#   test_xsp   the protocol code (xsp.c)
#   test_card  the file commands (card.c) on FatFs, on a disk image in memory.
#              Needs the FatFs library: a cmake build fetches it into
#              ../build/_deps, or set FATFS to its src folder.
CC ?= cc
FATFS ?= ../build/_deps/fatfs_pico-src/src
FF = $(FATFS)/ff15/source

all: test_xsp test_card

test_xsp: test_xsp.c ../xsp.c ../xsp.h
	$(CC) -O2 -Wall -Wextra -o $@ test_xsp.c ../xsp.c -lm
	./$@

test_card: test_card.c ../card.c ../card.h ../xsp.c
	$(CC) -O1 -g -Wall -Wextra -Istubs -I$(FATFS)/include -I$(FF) -o $@ \
	    test_card.c ../card.c ../xsp.c $(FF)/ff.c $(FF)/ffunicode.c $(FF)/ffsystem.c -lm
	./$@

clean:
	rm -f test_xsp test_card
.PHONY: all clean
