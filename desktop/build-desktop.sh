#!/bin/bash
# Runs in the macplus-build container (from build-userland.sh): builds
# Nano-X (Microwindows, desktop/microwindows) and adds the desktop to the
# root given, ~/work/rootfs-desktop.
# MAC68030=1: the 68030 Macs' (ELF;
# Makefile.nugget), from
# build-userland.sh's CROSS and PATH, with a libhfs of its own.
set -e
R=$1
CROSS=${CROSS:-m68k-macplus-uclinux-uclibc-}
W=/home/build/work
HFS=$W/hfsutils/libhfs
if [ -n "$MAC68030" ]; then
  # libhfs alone (for the file manager): the Plus's comes from hfs/build-hfs.sh
  HFS=$W/hfsutils-mac68030/libhfs
  rm -rf ${HFS%/libhfs} && cp -a /hfs/hfsutils-3.2.6 ${HFS%/libhfs}
  HCF="-Os -m68030 -DNUGGET=1 -ffunction-sections -fdata-sections -std=gnu89"
  HCF="$HCF -Wno-implicit-int -Wno-implicit-function-declaration"
  (cd $HFS && CC=${CROSS}gcc AR=${CROSS}ar RANLIB=${CROSS}ranlib CFLAGS="$HCF" \
     ./configure --host=m68k-linux --build=x86_64-linux >/dev/null &&
   make -s libhfs.a 2>&1 | grep -E "error" || true)
fi
FLTHDR=$(ls /home/build/x-tools/*/bin/*flthdr | head -1)
[ -z "$MAC68030" ] || FLTHDR=true		# (ELF: no bFLT header)
S=$W/nanox
# A fresh copy of the source with our files and changes
rm -rf $S && mkdir -p $S && cp -a /desktop/microwindows/src/. $S/
cp /desktop/Makefile.nugget /desktop/m68kmem.S $S/
cp /desktop/nxfiles.c /desktop/nxdoubles.c /desktop/nugedit.c /desktop/nugmon.c /desktop/eyes.c /desktop/nxapps.c \
   /desktop/network.c /desktop/settings.c /desktop/about.c /desktop/nuginstall.c /desktop/wallpaper.c /desktop/fmclient.[ch] /desktop/clip.h /desktop/cmdkey.h /desktop/romcursor.h /desktop/screen.h /desktop/aboutlogo.h $S/demos/nanox/
# FrogSurf's source isn't public: it's built only where desktop/frogsurf is
FROG=; [ -n "$NET" ] && [ -f /desktop/frogsurf/nxfrogsurf.c ] && FROG=1
[ -n "$FROG" ] && mkdir -p $S/demos/nanox/frogsurf && cp /desktop/frogsurf/*.[ch] $S/demos/nanox/frogsurf/
cp /hfs/fsave.c /hfs/fsave.h /hfs/floppysaver.c $S/demos/nanox/	# Floppy Saver (app, command)
cp /desktop/mwconfig.nugget $S/include/
# the cursor the kernel draws, shared with the server (engine/devmouse.c)
cp /src/linux/arch/m68k/include/asm/macplus_cursor.h $S/include/
# (desktop/microwindows has our changes in place; microwindows.patch records them)
# the programs in nxapps: FrogSurf needs the network, so it's only on the
# networking set's desktop disk, where Landmine makes room for it (the root
# is held in RAM); Landmine there instead without FrogSurf's source
MULTI="eyes nxcalc nugedit nxterm nxdoubles nugmon network settings about nuginstall wallpaper"
# MAC68030: no NuggetInstall (it installs onto the Plus's floppies and disks,
# through its floppy driver's ioctls)
[ -n "$MAC68030" ] && MULTI=${MULTI/ nuginstall/}
# (nor Network on its single disk, whose kernel has no TCP/IP)
[ -n "$NET" ] || MULTI=${MULTI/ network/}
if [ -n "$FROG" ]; then MULTI="$MULTI frogsurf"; else MULTI="$MULTI nxmine"; fi
make -s -C $S -f Makefile.nugget -j$(nproc) CROSS=$CROSS FLTHDR=$FLTHDR HFS=$HFS MULTI="$MULTI" ${MAC68030:+MAC68030=1} 2>&1 | grep -E "error|warning: implicit|undefined" || true
# MAC68030: stripped, and the ELF with symbols kept as bin/*.gdb, as elf2flt
# leaves them for the Plus (for profiling)
if [ -n "$MAC68030" ]; then
  for b in $S/bin/nano-X $S/bin/nxapps $S/bin/nxfiles; do
    cp $b $b.gdb && ${CROSS}strip $b
  done
fi
for b in $S/bin/*; do
  [ -f "$b" ] && [ "${b%.gdb}" = "$b" ] || continue
  install -m 755 $b $R/bin/
done
# each program in nxapps under its own name (nxapps.c runs the one it's run as;
# nuginstall: /bin/nuggetinstall is the shell's installer, a script)
for a in $MULTI; do ln -sf nxapps $R/bin/$a; done
ln -sf nxapps $R/bin/xeyes	# (Eyes, as X called it)
install -m 755 /desktop/desktop $R/bin/desktop
install -m 755 /desktop/quitdesktop $R/bin/quitdesktop
# FloppySaver: the file manager run under that name (its code runs in place:
# a link costs no RAM, a program of its own would hold a second libhfs)
# (not on the MAC68030: it formats through the Plus's floppy driver; fdformat there)
if [ -z "$MAC68030" ]; then
  ln -sf nxfiles $R/bin/FloppySaver
  ln -sf nxfiles $R/bin/floppysaver	# the command, as on the networking disk
fi
# /apps: the desktop's programs, under their own names (the file manager's
# Applications)
mkdir -p $R/apps
for a in "Terminal:nxterm" "Eyes:eyes" "Calculator:nxcalc" "Landmine:nxmine" \
         "NugEdit:nugedit" "NugMon:nugmon" "Doubles:nxdoubles" "FloppySaver:FloppySaver" "NuggetInstall:nuginstall" \
         "Quit Desktop:quitdesktop"; do
  [ -e "$R/bin/${a#*:}" ] && ln -sf "/bin/${a#*:}" "$R/apps/${a%%:*}"
done
[ -n "$FROG" ] && ln -sf /bin/frogsurf "$R/apps/FrogSurf"
ls -l $S/bin | grep -v gdb | awk 'NR>1 {printf "%s %s, ", $9, $5} END {print ""}'
