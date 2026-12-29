#!/bin/bash
# Runs in the macplus-build container: builds boot.bin and stage2.bin, and
# from each kernel + ROMfs image given (NAME=FILE, made by mkimage.sh) a
# compressed stream build/stream-NAME.bin for mkfloppy.py: the kernel's
# gzip stream, the ROMfs's, then their total size (4 bytes, big endian).
# The kernel is the same in every image, so it's compressed once and every
# stream starts with the same bytes (what lets them share a disk 1).
# MAC68030=1: the 68030 Macs' loader, and each FILE is a root cpio
# (docker/mkcpio.sh) to go with the kernel in kbuild-mac68030 (kbuild-mac68030-net
# with NET=1); the stream is the kernel's gzip stream (its image from
# 0x1000), the cpio's, then the length of the first, the kernel's _end and
# its unpacked size (4 bytes each, big endian).
set -e
cd /floppy
P=m68k-macplus-uclinux-uclibc-
K=/src/linux
if [ -n "$MAC68030" ]; then
  KO=/home/build/work/kbuild-mac68030${NET:+-net}
  CPU=-m68030; DEFS=-DMAC68030
else
  KO=/home/build/work/kbuild${NET:+-net}
  CPU=-m68000; DEFS=
fi
B=/floppy/build
mkdir -p /tmp/fl $B
rm -f $B/stream-*.bin

${P}gcc $CPU $DEFS -c -o /tmp/fl/boot.o boot.S
${P}ld -Ttext=0 --oformat binary -o boot.bin /tmp/fl/boot.o
echo "boot.bin: $(stat -c %s boot.bin) bytes (max $((1024 - 0x8A)))"

${P}gcc $CPU $DEFS -mno-sep-data -std=gnu11 -Os -ffreestanding -fno-builtin -nostdlib -fno-pic \
  -mstrict-align -fno-store-merging -fno-asynchronous-unwind-tables \
  -D__KERNEL__ -I$K/include -I$K/arch/m68k/include -I$KO/include -I$KO/arch/m68k/include/generated \
  -I$K/include/uapi -I$K/arch/m68k/include/uapi -I$KO/arch/m68k/include/generated/uapi \
  -include $K/include/linux/compiler-version.h -include $K/include/linux/kconfig.h \
  -c -o /tmp/fl/stage2.o stage2.c
${P}ld -T stage2.ld -o /tmp/fl/stage2.elf /tmp/fl/stage2.o $(${P}gcc -print-libgcc-file-name)
${P}objcopy -O binary /tmp/fl/stage2.elf $B/stage2.bin
s2=$(stat -c %s $B/stage2.bin)
end=$(${P}nm /tmp/fl/stage2.elf | awk '/ _end$/{print $1}')
echo "stage2: $s2 bytes, ends at 0x$end (limit 0x3C4000)"
[ $((0x$end)) -le $((0x3C4000)) ] || { echo "stage 2 too big"; exit 1; }

# zopfli writes standard gzip, just smaller than gzip -9
gz() { zopfli --gzip -i${ZOPFLI_ITER:-15} -c "$1"; }
be32() { printf "$(printf '\\%03o' $(($1 >> 24 & 255)) $(($1 >> 16 & 255)) $(($1 >> 8 & 255)) $(($1 & 255)))"; }
[ $# -gt 0 ] || exit 0	# (only the loader)
klen=$(( 0x$(${P}nm $KO/vmlinux | awk '/ __bss_start$/{print $1}') - 0x1000 ))
if [ -n "$MAC68030" ]; then
  # (the ELF kernel: Debian's binutils)
  X=m68k-linux-gnu-
  # (its init sections follow the BSS, which is zeros in this image)
  kend=0x$(${X}nm $KO/vmlinux | awk '/ _end$/{print $1}')
  ${X}objcopy -O binary $KO/vmlinux /tmp/fl/kernel.bin
  klen=$(stat -c %s /tmp/fl/kernel.bin)
  [ $((0x1000 + klen)) -le $((kend)) ] || { echo "kernel.bin: $klen bytes, past _end $kend"; exit 1; }
  gz /tmp/fl/kernel.bin > /tmp/fl/kernel.gz
  for spec in "$@"; do
    name=${spec%%=*}; cpio=${spec#*=}
    gz $cpio > /tmp/fl/root.gz
    { cat /tmp/fl/kernel.gz /tmp/fl/root.gz
      be32 $(stat -c %s /tmp/fl/kernel.gz); be32 $((kend)); be32 $klen; } > $B/stream-$name.bin
    echo "image $name: kernel $klen -> $(stat -c %s /tmp/fl/kernel.gz), root $(stat -c %s $cpio) -> $(stat -c %s /tmp/fl/root.gz) bytes, _end $kend"
  done
  exit 0
fi
first=
for spec in "$@"; do
  name=${spec%%=*}; img=${spec#*=}
  head -c $klen $img > /tmp/fl/kernel.bin
  if [ -z "$first" ]; then
    first=$img
    cp /tmp/fl/kernel.bin /tmp/fl/kernel.first
    gz /tmp/fl/kernel.bin > /tmp/fl/kernel.gz
  else
    cmp -s /tmp/fl/kernel.bin /tmp/fl/kernel.first || { echo "$img: not the same kernel as $first"; exit 1; }
  fi
  tail -c +$((klen + 1)) $img > /tmp/fl/romfs.bin
  gz /tmp/fl/romfs.bin > /tmp/fl/romfs.gz
  { cat /tmp/fl/kernel.gz /tmp/fl/romfs.gz
    be32 $(stat -c %s $img); } > $B/stream-$name.bin
  echo "image $name: kernel $klen -> $(stat -c %s /tmp/fl/kernel.gz), romfs $(stat -c %s /tmp/fl/romfs.bin) -> $(stat -c %s /tmp/fl/romfs.gz) bytes"
done
