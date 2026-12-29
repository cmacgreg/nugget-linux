#!/bin/bash
# Runs in the macplus-build container (from build-userland.sh, for the
# set): builds hfsutils (hfs/hfsutils-3.2.6, the command-line tools for
# Macintosh HFS disks: hmount, hls, hcopy, hformat ...) as one bFLT program,
# hfsutil, and installs it with its links into the root given.
set -e
R=$1
CROSS=${CROSS:-m68k-macplus-uclinux-uclibc-}
W=/home/build/work
# MAC68030=1: static ELF, with build-userland.sh's CROSS and PATH, and no
# Floppy Saver (it is for the Plus's 400K/800K drive): hfsutil.c names
# floppysaver_main under NUGGET, so a stub stands in, with no link to it
S=$W/hfsutils${MAC68030:+-mac68030-cli}
rm -rf $S && cp -a /hfs/hfsutils-3.2.6 $S
if [ -n "$MAC68030" ]; then
  printf 'int floppysaver_main(int c, char **v) { return 1; }\n' > $S/floppysaver.c
  FSAVE=floppysaver.o; LINKS=
else
  cp /hfs/floppysaver.c /hfs/fsave.c /hfs/fsave.h $S/
  FSAVE="floppysaver.o fsave.o"; LINKS=floppysaver
fi
cd $S
export CC="${CROSS}gcc" AR="${CROSS}ar" RANLIB="${CROSS}ranlib"
if [ -n "$MAC68030" ]; then
  export CFLAGS="-Os -m68030 -ffunction-sections -fdata-sections -DNUGGET=1 -std=gnu89 -Wno-implicit-int -Wno-implicit-function-declaration"
  export LDFLAGS="-static -s -Wl,--gc-sections"
else
  SYS="--sysroot=$W/sysroot-bb"
  export CFLAGS="$SYS -Os -m68000 -msep-data -fno-common -ffunction-sections -fdata-sections -DNUGGET=1 -std=gnu89 -Wno-implicit-int -Wno-implicit-function-declaration"
  export LDFLAGS="$SYS -m68000 -msep-data -Wl,-elf2flt -Wl,-move-rodata -Wl,--gc-sections -Wl,-u,__mulsi3,-u,__divsi3,-u,__udivsi3,-u,__modsi3,-u,__umodsi3"
fi
./configure --host=m68k-linux --build=x86_64-linux --without-tcl --without-tk >/dev/null
# (with floppysaver: an applet, sharing libhfs)
make -s hfsutil CLIOBJS="hattrib.o hcd.o hcopy.o hdel.o hformat.o hls.o hmkdir.o hmount.o hpwd.o hrename.o hrmdir.o humount.o hvol.o $FSAVE" \
  2>&1 | grep -E "error|undefined|warning: implicit" || true
[ -n "$MAC68030" ] || $(ls /home/build/x-tools/*/bin/*flthdr | head -1) -s 12288 hfsutil >/dev/null
install -m 755 hfsutil $R/bin/hfsutil
for t in hattrib hcd hcopy hdel hdir hformat hls hmkdir hmount hpwd hrename hrmdir humount hvol $LINKS; do
  ln -sf hfsutil $R/bin/$t
done
echo "hfsutil: $(stat -c %s hfsutil) bytes"
