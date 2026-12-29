#!/bin/bash
# Build bootable 800K Linux floppies.
#   ./make-floppy.sh plus       -> floppy/linux-plus.dsk + .image  (real Mac Plus):
#                                  the base system on one disk (a shell, no
#                                  networking: its kernel doesn't fit one disk)
#   ./make-floppy.sh plus set   -> floppy/linux-plus-set.dsk (disk 1) and
#                                  linux-plus-set-2.dsk: networking (the
#                                  EN/SC, SLIP on the printer port) and the Nano-X
#                                  desktop with FrogSurf. (It had a networking-only
#                                  disk 2 as well, with the command-line HFS
#                                  tools: dropped, the desktop does it all.)
#   ./make-floppy.sh mame [set] -> the same for MAME (its SCC clock differs)
#   ./make-floppy.sh mac68030      -> floppy/linux-mac68030.dsk + .image: a 1440K
#                                  disk for 68030 Macs (MMU kernel, an
#                                  ELF base system and the desktop as its
#                                  initrd), for 4 MB
#   ./make-floppy.sh mac68030 net  -> floppy/linux-mac68030-set.dsk and
#                                  linux-mac68030-set-2.dsk: the same with SLIP
#                                  networking, SCSI and file systems (6 MB)
# "net" is another name for "set". The set's kernel has networking, which is
# what puts it on two disks. SPLIT=<bytes> caps disk 1, to test the swap.
set -e
cd "$(dirname "$0")"
. docker/engine.sh
TARGET=${1:-plus}
case $TARGET in
  plus) TC=10 ;;
  mame) TC=11 ;;
  mac68030) TC= ;;
  *) echo "usage: $0 plus|mame|mac68030 [set]"; exit 1 ;;
esac
NET=
case ${2:-} in
  set|net) NET=1 ;;
  "") ;;
  *) echo "usage: $0 plus|mame|mac68030 [set]"; exit 1 ;;
esac
NAME=linux-$TARGET${NET:+-set}
# Python with machfs (HFS writer): python3 -m venv .venv && .venv/bin/pip install machfs==1.3
PY=${PY:-$PWD/.venv/bin/python}
VOLS="-v macplus-xtools:/home/build/x-tools -v macplus-work:/home/build/work -v $PWD/src:/src -v $PWD:/out -v $PWD/docker:/scripts -v $PWD/floppy:/floppy -v $PWD/userland:/userland -v $PWD/desktop:/desktop -v $PWD/hfs:/hfs"

# The Nugget Linux banner at the top of the boot messages (edit asciilogo.txt;
# the userland build installs it too, for the console above the shell)
python3 -I mklogo.py asciilogo.txt > src/linux/arch/m68k/68000/macplus/nugget_logo.h

if [ $TARGET = mac68030 ]; then
# An ELF userland (the m68k-mac68030-linux toolchain: MAC68030=1
# docker/build-toolchain.sh); the kernel is built with Debian's gcc.
$DOCKER run --rm $PODMAN_KEEPID -e MAC68030=1 -e NET=$NET -e LIBC=${LIBC:-} -e TOOLS=${TOOLS:-} $VOLS macplus-build bash -c '
  set -e -o pipefail	# (a failed script stops it, grep after it or not)
  W=/home/build/work
  R=$W/rootfs-mac68030${NET:+-net}
  C=/floppy/build/root-mac68030${NET:+-net}.cpio
  /userland/build-userland.sh | grep -E "per-process|rootfs|WARNING|busybox$|error:|undefined|nano-X"
  CROSS=m68k-linux-gnu- /scripts/kbuild.sh vmlinux >$W/kbuild.log 2>&1 && ok=1 || ok=
  grep -iE "error|warning:" $W/kbuild.log | grep -v -E "no previous prototype" || true
  [ -n "$ok" ] || { echo "the kernel build failed"; exit 1; }
  /scripts/mkcpio.sh $R $C
  /floppy/build.sh base=$C 2>&1 | grep -E "image|stage2|boot.bin|error"'
else
# image.bin (for MAME's direct boot, mame/boot-linux.lua) is the base system,
# or the set with the desktop disk 2.
$DOCKER run --rm $PODMAN_KEEPID -e CROSS=m68k-macplus-uclinux-uclibc- -e MACPLUS_SCC_TC=$TC -e NET=$NET -e TOOLS=${TOOLS:-} -e PROF=${PROF:-} $VOLS macplus-build bash -c '
  set -e -o pipefail	# (a failed script stops it, grep after it or not)
  [ -d /home/build/work/sysroot-bb ] || /scripts/build-uclibc.sh | tail -1
  /userland/build-userland.sh | grep -E "per-process|rootfs|WARNING"
  W=/home/build/work
  /scripts/kbuild.sh >$W/kbuild.log 2>&1 && ok=1 || ok=
  grep -iE "error|warning:" $W/kbuild.log | grep -v -E "no previous prototype|retain. attribute ignored" || true
  [ -n "$ok" ] || { echo "the kernel build failed"; exit 1; }
  if [ -n "$NET" ]; then
    /scripts/mkimage.sh $W/rootfs-desktop /out/image.bin
    /floppy/build.sh desktop=/out/image.bin 2>&1 | grep -E "image|stage2|boot.bin|error"
  else
    /scripts/mkimage.sh $W/rootfs /out/image.bin
    /floppy/build.sh base=/out/image.bin 2>&1 | grep -E "image|stage2|boot.bin|error"
  fi'
fi
cd floppy
if [ -n "$NET" ] && [ $TARGET != mac68030 ]; then
  STREAMS="--stream desktop,DESKTOP,build/stream-desktop.bin"
else
  STREAMS="--stream base,,build/stream-base.bin"
fi
# bootblock-header.bin: the first 138 bytes of a Mac OS boot floppy's boot blocks
$PY -I mkfloppy.py --header bootblock-header.bin --boot boot.bin --stage2 build/stage2.bin \
  $STREAMS --out $NAME.dsk ${SPLIT:+--split $SPLIT} $([ $TARGET = mac68030 ] && echo --size 1440)
# (a single disk has no -2 files: ls says so and fails, which set -e would stop on)
FILES=$(ls $NAME.dsk $NAME.image $NAME-2*.dsk $NAME-2*.image 2>/dev/null || true)
ls -l $FILES
# Real-Plus builds also go to minivmac/, if there is one (disk1.dsk is what
# Mini vMac boots).
if [ $TARGET = plus ] && [ -d ../minivmac ]; then
  rm -f ../minivmac/$NAME-2*.dsk ../minivmac/$NAME-2*.image
  cp $FILES ../minivmac/
fi
