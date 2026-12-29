#!/bin/bash
# Runs in the macplus-build container (from build-userland.sh, for the
# PowerBook 170's set, with its CROSS and PATH): e2fsck (e2fsprogs 1.41.14:
# half the size of 1.47's) and pdisk (Mac partition maps), static ELF, into
# the root given. The sources: get-sources.sh.
set -e -o pipefail
R=$1
W=/home/build/work
rm -rf $W/disktools && mkdir -p $W/disktools
cp -a /src/e2fsprogs /src/pdisk $W/disktools/

cd $W/disktools/e2fsprogs
# (configure as it came: not made again by an autoconf of today)
find . -name '*.in' -exec touch -d '2010-12-22' {} +
touch -d '2010-12-23' aclocal.m4 && touch configure
NOERR="-Wno-error=incompatible-pointer-types -Wno-error=implicit-function-declaration -Wno-error=int-conversion -Wno-error=implicit-int"
./configure --host=${CROSS%-} --disable-nls --disable-shared --disable-uuidd --disable-fsck \
  --disable-defrag --disable-imager --disable-resizer --disable-debugfs \
  --disable-e2initrd-helper --disable-tdb CC=${CROSS}gcc AR=${CROSS}ar RANLIB=${CROSS}ranlib \
  CFLAGS="-Os -ffunction-sections -fdata-sections -std=gnu89 $NOERR" \
  LDFLAGS="-static -Wl,--gc-sections" >../e2fsck.log 2>&1 || { tail -20 ../e2fsck.log; exit 1; }
{ make -C util subst && make -C lib/et && make -C lib/ext2fs ext2_err.h && for d in ss e2p uuid blkid ext2fs; do make -j$(nproc) -C lib/$d || exit 1; done &&
  make -C e2fsck BUILD_CC=gcc e2fsck; } >>../e2fsck.log 2>&1 || { tail -20 ../e2fsck.log; exit 1; }
${CROSS}strip -o $R/sbin/e2fsck e2fsck/e2fsck

cd $W/disktools/pdisk/external/bsd/pdisk/dist
# uClibc has no sys_errlist, nor llseek under that name; the rest is NetBSD's
sed -i 's/value < sys_nerr/1/; s/sys_errlist\[value\]/strerror(value)/' errors.c
cat > compat.h <<'H'
#define _LARGEFILE64_SOURCE
#define __printflike(a, b) __attribute__((format(printf, a, b)))
#define __dead __attribute__((noreturn))
#include <string.h>
#include <stdlib.h>
#include <stdint.h>
#include <sys/types.h>
#include <unistd.h>
#include <fcntl.h>
#define llseek lseek64
H
${CROSS}gcc -Os -std=gnu89 -Wno-error=incompatible-pointer-types -Wno-error=int-conversion \
  -Wno-error=implicit-int -Werror=implicit-function-declaration -D__unix__ -include ./compat.h -I. \
  -ffunction-sections -fdata-sections -static -s -Wl,--gc-sections -o $R/sbin/pdisk \
  bitfield.c convert.c deblock_media.c dump.c errors.c file_media.c hfs_misc.c io.c \
  layout_dump.c media.c partition_map.c pathname.c pdisk.c util.c validate.c \
  >../pdisk.log 2>&1 || { tail -20 ../pdisk.log; exit 1; }
echo "rootfs disk tools: e2fsck $(stat -c %s $R/sbin/e2fsck), pdisk $(stat -c %s $R/sbin/pdisk) bytes"
