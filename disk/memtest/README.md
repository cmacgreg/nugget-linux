# memtest: a RAM test for 68030 Macs, started by EMILE or from its own floppy

EMILE starts it like a Linux kernel (any m68k ELF works), so EMILE itself needs no change:

    title Memory test
    kernel ext2:(sd0,0)/boot/memtest

Build: `EMILESRC=dir disk/memtest/build.sh` (it borrows EMILE's 8x16 font), then copy `memtest.elf` to `/boot/memtest`.

Or a 1440K floppy that starts straight into it, with no disk needed (the Linux floppies' loader, 4 MB or more):

    EMILESRC=dir disk/memtest/floppy.sh memtest.dsk

(EMILE's 8x16 font is in its `second/font_8x16.c`; our older branches with a 6x12 one don't have it.)

- One pass takes about 2 minutes for 8 MB on an SE/30, 4 for 16 MB (MAME's clock).
- MMU, data cache and interrupts off. It runs until the reset button and writes nothing to the disk.
- Part 1 tests all RAM above its own 32 KB; part 2 runs from the top of RAM and tests the rest.
- Tests: address in address, March C- with five patterns, random, and a 10 s hold of zeros and ones.
- An error shows the address, the value wanted, the value read, the value of a second read, and the test. "bits" collects every
  bit that was ever wrong. If the second read is right, the read failed, not the cell.
- A bad cell in its own first 32 KB can stop it before it says anything.
