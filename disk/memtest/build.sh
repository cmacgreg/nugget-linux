#!/bin/bash
# Build memtest.elf, a RAM test that EMILE starts like a kernel, in the macplus-build container.
#   EMILESRC=dir disk/memtest/build.sh      (EMILE's checkout: its 8x16 font)
# emile.conf:  title Memory test
#              kernel ext2:(sd0,0)/boot/memtest
set -e
cd "$(dirname "$0")"; [ -n "$EMILESRC" ] || { echo "usage: EMILESRC=dir $0" >&2; exit 1; }
E=$(realpath "$EMILESRC"); . ../../docker/engine.sh
$DOCKER run --rm $PODMAN_KEEPID -v "$PWD":/w -v "$E/second":/f:ro -w /w macplus-build sh -ec '
D="-DHOME=32768 -DSTATE=20480"
m68k-linux-gnu-gcc -m68030 -msoft-float -mpcrel -O2 -ffreestanding -fno-builtin -fno-toplevel-reorder -fno-stack-protector \
  -fomit-frame-pointer -fno-jump-tables -fno-tree-loop-distribute-patterns -nostdlib -static -Wall -Wno-pointer-sign -I/f \
  $D -o memtest.elf start.S memtest.c -Wl,-Ttext=0x1000,-e,_start,-n,--build-id=none,-z,noexecstack -lgcc
m68k-linux-gnu-strip -s memtest.elf; m68k-linux-gnu-readelf -lW memtest.elf | grep "LOAD\|Entry"; m68k-linux-gnu-size memtest.elf'
