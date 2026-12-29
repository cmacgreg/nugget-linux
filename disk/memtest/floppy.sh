#!/bin/bash
# A floppy (1440K) that starts straight into the memory test, for the SE/30, the PowerBook 170 and
# other 68030 Macs: the Linux floppies' loader, with memtest in the kernel's place.
#   EMILESRC=dir disk/memtest/floppy.sh OUT.dsk      (WORK: the build's podman volume, macplus-work)
# SIZE=800: an 800K one.
# The loader's build needs the headers of a MAC68030 kernel built there (./make-floppy.sh mac68030).
set -e
OUT=$(realpath "${1:?usage: EMILESRC=dir $0 OUT.dsk}")
export EMILESRC=$(realpath "${EMILESRC:?EMILESRC=dir: a checkout of EMILE, for its font}")
cd "$(dirname "$0")/../.."; . docker/engine.sh
disk/memtest/build.sh
T=$(mktemp -d); trap 'rm -rf $T' EXIT
$DOCKER run --rm $PODMAN_KEEPID -e MAC68030=1 -e NET=${NET:-} -v macplus-xtools:/home/build/x-tools -v ${WORK:-macplus-work}:/home/build/work \
  -v "${LINUX:-$PWD/src/linux}":/src/linux:ro -v "$PWD/floppy":/floppy -v "$PWD/disk/memtest":/m:ro -v "$T":/t macplus-build bash -ec '
  /floppy/build.sh 2>&1 | grep -E "stage2:|boot.bin|error"
  m68k-linux-gnu-objcopy -O binary /m/memtest.elf /t/mem.bin'
# The stream (floppy/build.sh): the "kernel" from 0x1000, a root (none here: one byte), then the
# length of the first, its end, where the loader puts the bootinfo, and its unpacked size.
python3 -I - "$T/mem.bin" disk/memtest/memtest.elf "$T/stream.bin" <<'P'
import gzip, struct, sys
k = open(sys.argv[1], 'rb').read(); e = open(sys.argv[2], 'rb').read()
off, = struct.unpack('>I', e[28:32]); size, n = struct.unpack('>HH', e[42:46])
end = 0                                 # memtest looks for the bootinfo at its _end, rounded up to 4
for i in range(n):
    typ, _, va, _, _, mem = struct.unpack('>6I', e[off+i*size:off+i*size+24])
    if typ == 1: end = max(end, va + mem)
end = (end + 3) & ~3; assert end >= 0x1000 + len(k)
z = gzip.compress(k, 9, mtime=0)
open(sys.argv[3], 'wb').write(z + gzip.compress(b'\0', 9, mtime=0) + struct.pack('>III', len(z), end, len(k)))
print('memtest: %d bytes, to 0x%x' % (len(k), end))
P
${PY:-$PWD/.venv/bin/python} -I floppy/mkfloppy.py --header floppy/bootblock-header.bin --boot floppy/boot.bin \
  --stage2 floppy/build/stage2.bin --stream base,,$T/stream.bin --out "$OUT" --size ${SIZE:-1440}
