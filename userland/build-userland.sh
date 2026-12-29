#!/bin/bash
# Runs in the macplus-build container. Builds a bFLT BusyBox and stages the
# ROMfs root in ~/work/rootfs (NET=1: ~/work/rootfs-net, with the network
# applets and files, and ~/work/rootfs-desktop: that plus the desktop).
# MAC68030=1: the 68030 Macs', ELF with the MMU, in ~/work/rootfs-mac68030
# (rootfs-mac68030-net with NET=1), from the m68k-mac68030-linux toolchain
# (docker/build-toolchain.sh; LIBC=uclibc, the default, or musl).
set -e
BB_VER=1.36.1
U=/userland
W=/home/build/work
if [ -n "$MAC68030" ]; then
  CROSS=m68k-mac68030-linux-${LIBC:-uclibc}-
  PATH=$(echo /home/build/x-tools/${CROSS%-}/bin):$PATH
  SFX=-mac68030${NET:+-net}
  FRAGS="$U/busybox-nommu-base.config $U/macplus.frag $U/mac68030.frag${NET:+ $U/macplus-net.frag $U/mac68030-net.frag}"
  # musl has no GNU regex API (re_search), which vi's regex search uses
  [ "$LIBC" = musl ] && { echo "# CONFIG_FEATURE_VI_REGEX_SEARCH is not set" > $W/musl.frag; FRAGS="$FRAGS $W/musl.frag"; }
else
  CROSS=m68k-macplus-uclinux-uclibc-
  SFX=${NET:+-net}
  FRAGS="$U/busybox-nommu-base.config $U/macplus.frag${NET:+ $U/macplus-net.frag}"
fi
mkdir -p ~/src
[ -f ~/src/busybox-$BB_VER.tar.bz2 ] || wget -q -O ~/src/busybox-$BB_VER.tar.bz2 https://busybox.net/downloads/busybox-$BB_VER.tar.bz2
echo "b8cc24c9574d809e7279c3be349795c5d5ceb6fdf19ca709f80cde50e47de314  $HOME/src/busybox-$BB_VER.tar.bz2" | sha256sum -c --quiet
rm -rf $W/busybox$SFX && mkdir -p $W/busybox$SFX && cd $W/busybox$SFX
tar xf ~/src/busybox-$BB_VER.tar.bz2 && cd busybox-$BB_VER
# ls: no lstat a name when listing names (the type from readdir does), and
# its colours without printf -- most of the wait before ls printed (see it)
patch -s -p1 < $U/busybox-ls.patch
# eject: with no device named, the floppy
patch -s -p1 < $U/busybox-eject.patch
# httpd: / gave 404 with CGI but no passwords (index.html cut off the name,
# and put back only with passwords)
patch -s -p1 < $U/busybox-httpd.patch
/src/linux/scripts/kconfig/merge_config.sh -m -Q -O . $FRAGS >/dev/null
yes "" | make ARCH=m68k CROSS_COMPILE=$CROSS oldconfig >/dev/null
make ARCH=m68k CROSS_COMPILE=$CROSS -j$(nproc) busybox_unstripped busybox.links 2>&1 | grep -E "error|Error" || true
R=$W/rootfs$SFX
if [ -n "$MAC68030" ]; then
  file busybox_unstripped | grep -q "ELF 32-bit MSB executable, Motorola m68k" || { file busybox_unstripped; echo "not ELF"; exit 1; }
  ${CROSS}strip -o busybox busybox_unstripped
  ls -l busybox
  ${CROSS}size busybox_unstripped | tail -1 | awk '{print "busybox per-process RAM: " $2 + $3 " bytes (data + bss, before the stack)"}'
  rm -rf $R && mkdir -p $R/{bin,sbin,etc,proc,dev,root,tmp,mnt}
  cp busybox $R/bin/busybox
  while read -r p; do
    case "$p" in ""|/bin/busybox) continue;; esac
    mkdir -p "$R${p%/*}"; ln -sf /bin/busybox "$R$p"
  done < busybox.links
  ln -sf /bin/busybox $R/sbin/init
  # The small C programs, static ELF (not fdcopy and nuggetinstall: they
  # use the Plus floppy driver's ioctls, macplus/floppy.c)
  for t in fetch askfirst; do
    ${CROSS}gcc -Os -DMAC68030 -static -ffunction-sections -fdata-sections -Wl,--gc-sections -s -o $R/bin/$t $U/$t.c
  done
  # fdtype (see fdtype.c): a floppy's format, chosen before fdformat
  ${CROSS}gcc -Os -static -ffunction-sections -fdata-sections -Wl,--gc-sections -s -o $R/bin/fdtype $U/fdtype.c
  # (evtest has its own system calls and _start, for no C library)
  ${CROSS}gcc -Os -static -fno-pic -ffreestanding -fno-builtin -nostdlib -s -o $R/bin/evtest $U/evtest.c -lgcc
  if [ -n "$TOOLS" ]; then
    for t in $U/tools/*.c; do
      ${CROSS}gcc -Os -static -s -o $R/bin/$(basename $t .c) $t -lm
    done
  fi
else
file busybox_unstripped | grep -q BFLT || { file busybox_unstripped; echo "not bFLT"; exit 1; }
ls -l busybox_unstripped
# Each process gets one contiguous power-of-two block for data + bss +
# stack (+ its arguments). Under 32 KB, starting a program needs only a free
# 32 KB block, which matters once 4 MB of RAM is fragmented.
FLTHDR=$(ls /home/build/x-tools/*/bin/*flthdr | head -1)
$FLTHDR -s 10240 busybox_unstripped >/dev/null
per=$($FLTHDR busybox_unstripped | awk '/Data Start/{ds=strtonum($3)} /BSS End/{be=strtonum($3)} /Stack Size/{st=strtonum($3)} END{print be-ds+st}')
echo "busybox per-process RAM: $per bytes (data + bss + stack)"
[ "$per" -le 31744 ] || echo "WARNING: busybox needs a 64 KB block per process now ($per bytes)"

rm -rf $R && mkdir -p $R/{bin,sbin,etc,proc,dev,root,tmp}
cp busybox_unstripped $R/bin/busybox
while read -r p; do
  case "$p" in ""|/bin/busybox) continue;; esac
  mkdir -p "$R${p%/*}"; ln -sf /bin/busybox "$R$p"
done < busybox.links
ln -sf /bin/busybox $R/sbin/init
# fetch: C (it was a shell script: 17 s in MAME; see fetch.c), built as BusyBox
# (libgcc's divide and multiply call each other with 16-bit branches: all
# in at once, as in desktop/Makefile.nugget), with BusyBox's small C library
# (the toolchain's own has threads: 55 KB, against 5.5)
${CROSS}gcc --sysroot=$W/sysroot-bb -Os -m68000 -msep-data -fno-common \
  -ffunction-sections -fdata-sections -Wl,--gc-sections -Wl,-elf2flt -Wl,-move-rodata \
  -Wl,-u,__mulsi3,-u,__divsi3,-u,__udivsi3,-u,__modsi3,-u,__umodsi3 -o $R/bin/fetch $U/fetch.c
rm -f $R/bin/fetch.gdb
$FLTHDR -s 4096 $R/bin/fetch >/dev/null	# (2 KB of buffers on it)
install -m 755 $U/nuggetinstall $R/bin/nuggetinstall
# askfirst: the modem port's shell only on Enter (see askfirst.c), as fetch
${CROSS}gcc --sysroot=$W/sysroot-bb -Os -m68000 -msep-data -fno-common \
  -ffunction-sections -fdata-sections -Wl,--gc-sections -Wl,-elf2flt -Wl,-move-rodata \
  -o $R/bin/askfirst $U/askfirst.c
rm -f $R/bin/askfirst.gdb
$FLTHDR -s 1024 $R/bin/askfirst >/dev/null
# fdcopy: nuggetinstall's one-drive copy (see fdcopy.c), as askfirst
${CROSS}gcc --sysroot=$W/sysroot-bb -Os -m68000 -msep-data -fno-common \
  -ffunction-sections -fdata-sections -Wl,--gc-sections -Wl,-elf2flt -Wl,-move-rodata \
  -o $R/bin/fdcopy $U/fdcopy.c
rm -f $R/bin/fdcopy.gdb
$FLTHDR -s 2048 $R/bin/fdcopy >/dev/null
# evtest: what the mouse/keyboard report (no C library, so about 1 KB)
${CROSS}gcc -Os -m68000 -fno-pic -mno-sep-data -ffreestanding -fno-builtin -nostdlib -Wl,-elf2flt -o $R/bin/evtest $U/evtest.c -lgcc
rm -f $R/bin/evtest.gdb
$FLTHDR -s 2048 $R/bin/evtest >/dev/null
# TOOLS=1: test programs from userland/tools too (not for the real disks)
if [ -n "$TOOLS" ]; then
  for t in $U/tools/*.c; do
    # (the thread-free uClibc, as BusyBox: the default one's stdio and
    # threads made a tool need a 64 KB block to start)
    ${CROSS}gcc --sysroot=/home/build/work/sysroot-bb -Os -m68000 -msep-data -fno-common -Wl,-elf2flt -Wl,-move-rodata -Wl,-u,__mulsi3,-u,__divsi3,-u,__udivsi3,-u,__modsi3,-u,__umodsi3 -o $R/bin/$(basename $t .c) $t -lm
    rm -f $R/bin/$(basename $t .c).gdb	# elf2flt's debug copy
    $FLTHDR -s 16384 $R/bin/$(basename $t .c) >/dev/null	# stdio needs more than 4 KB
  done
fi
fi
if [ -n "$NET" ]; then
  install -m 755 $U/net-up $R/bin/net-up
  # (eth-up: the EN/SC, on the Plus's SCSI port only)
  [ -n "$MAC68030" ] || install -m 755 $U/eth-up $R/bin/eth-up
  # (the root is read-only: net-up and eth-up write the name server here)
  ln -sf /tmp/resolv.conf $R/etc/resolv.conf
  printf '127.0.0.1\tlocalhost\n10.0.2.15\t%s\n' $([ -n "$MAC68030" ] && echo @H@ || echo macplus) > $R/etc/hosts
  mkdir -p $R/www/cgi-bin
  # (the MAC68030 build's page: @MAC@, and @H@ in hosts, filled in by /etc/hello)
  install -m 644 $U/www/index${MAC68030:+-mac68030}.html $R/www/index.html
  install -m 755 $U/www/fetch.cgi $R/www/cgi-bin/fetch
fi
# /etc/banner: clear the console, then the Nugget Linux banner (asciilogo.txt
# in the project root, which the build mounts at /out) and a blank line.
{ printf '\033[H\033[2J'; awk '{ sub(/[ \t]+$/, ""); print }' /out/asciilogo.txt; echo; } > $R/etc/banner
cat > $R/etc/inittab <<'TAB'
::sysinit:/bin/dmesg -n 4
::sysinit:/bin/mount -t proc proc /proc
::sysinit:/bin/mount -t ramfs tmp /tmp
::sysinit:/bin/cat /etc/banner
::sysinit:/bin/echo 'Nugget Linux on the Macintosh Plus. Command = Ctrl, Option = Alt, Command-` = Esc.'
tty1::respawn:-/bin/sh
ttyS0::respawn:/bin/askfirst
TAB
cat > $R/etc/profile <<'PRO'
export HOME=/root
export PATH=/bin:/sbin:/usr/bin
export PS1='macplus:\w# '
PRO
if [ -n "$MAC68030" ]; then
  # The same disk starts other 68030 Macs: /etc/mac says which this is, for
  # the prompt, the line under the banner, the hostname and the web page.
  cat > $R/etc/mac <<'MAC'
while read k m; do [ "$k" = Model: ] && break; done 2>/dev/null </proc/hardware
case "$m" in
  *PowerBook*) MAC=${m#Macintosh } ;;
  "") MAC=Macintosh ;;
  *) MAC=$m ;;
esac
case "$MAC" in
  "PowerBook 170") H=pb170 ;;
  *SE/30) H=se30 ;;
  *) H=mac ;;
esac
MAC
  sed -i "s/^export PS1='macplus:/. \/etc\/mac\nexport PS1=\$H':/" $R/etc/profile
  cat > $R/etc/hello <<'HELLO'
. /etc/mac
echo "Nugget Linux on the $MAC. Command = Ctrl, Option = Alt, Command-\` = Esc."
hostname $H
[ ! -f /etc/hosts ] || sed -i "s|@H@|$H|; s|@MAC@|$MAC|" /etc/hosts /www/index.html
HELLO
  sed -i "s|/bin/echo 'Nugget Linux on the Macintosh Plus.*|/bin/sh /etc/hello|" $R/etc/inittab
fi
# MAC68030: disks still mounted at a restart, clean
[ -z "$MAC68030" ] || echo '::shutdown:/bin/umount -a -r' >> $R/etc/inittab
# /etc/mtab: for umount -a
ln -sf /proc/mounts $R/etc/mtab
echo "rootfs: $(du -sk $R | cut -f1) KB, $(wc -l < busybox.links) applets"
# The networking set's disk 2: the root above (rootfs-net: no longer a
# disk of its own) plus Nano-X (desktop/build-desktop.sh), as rootfs-desktop.
# /etc/disk2 says which kind booted. (The MAC68030's disks have the desktop
# in their one root: below.)
if [ -n "$NET" ] && [ -z "$MAC68030" ]; then
  /hfs/build-hfs.sh $R		# Mac (HFS) disks: hmount, hls, hcopy ...
  echo net > $R/etc/disk2
  D=$W/rootfs-desktop
  rm -rf $D && cp -a $R $D
  # the root is held in RAM: the file manager has HFS built in, so the
  # desktop disk goes without the command-line HFS tools (111 KB)
  # (floppysaver too: the file manager has it, run as the FloppySaver app)
  for t in hfsutil hattrib hcd hcopy hdel hdir hformat hls hmkdir hmount hpwd hrename hrmdir humount hvol floppysaver; do
    rm -f $D/bin/$t
  done
  echo desktop > $D/etc/disk2
  sed -i "/Command-\` = Esc/a ::sysinit:/bin/echo 'Type desktop to start the desktop; quit it with Quit Desktop in its triangle menu.'" $D/etc/inittab
  /desktop/build-desktop.sh $D
  echo "rootfs-desktop: $(du -sk $D | cut -f1) KB"
fi
if [ -n "$MAC68030" ]; then
  # Mac (HFS) disks by command (hmount, hls, hcopy ...): on the set; the single
  # disk, for 4 MB, has the file manager's
  [ -z "$NET" ] || CROSS=$CROSS /hfs/build-hfs.sh $R
  # and e2fsck and pdisk, to set up or repair a hard disk
  [ -z "$NET" ] || CROSS=$CROSS $U/build-disktools.sh $R
  sed -i "/etc.hello/a ::sysinit:/bin/echo 'Type desktop to start the desktop; quit it with Quit Desktop in its triangle menu.'" $R/etc/inittab
  CROSS=$CROSS /desktop/build-desktop.sh $R
  echo "rootfs with the desktop: $(du -sk $R | cut -f1) KB"
fi
