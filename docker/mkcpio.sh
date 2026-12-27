#!/bin/bash
# Usage (in container): mkcpio.sh ROOTFS_DIR OUT_CPIO
# The PowerBook 170's root: ROOTFS_DIR as an (uncompressed) cpio for the
# kernel to unpack as an initrd, files owned by root. The kernel doesn't
# mount devtmpfs on an initramfs root, so the device nodes init needs are
# added here, and the inittab is the Plus's with a PB170 banner line and,
# first, devtmpfs on /dev (the disks: sda, fd0 ...).
set -e
ROOT=$1; OUT=$2
mkdir -p "$(dirname "$OUT")"
K=/home/build/work/kbuild-pb170${NET:+-net}
T=/tmp/cpio-root
rm -rf $T && cp -a "$ROOT" $T
sed -i "s|Nugget Linux on the Macintosh Plus\..*'|Nugget Linux on the PowerBook 170.'|" $T/etc/inittab
grep -q "PowerBook 170" $T/etc/inittab
sed -i '1i ::sysinit:/bin/mount -t devtmpfs dev /dev' $T/etc/inittab
cat > /tmp/cpio-dev.list <<L
nod /dev/console 600 0 0 c 5 1
nod /dev/tty0 600 0 0 c 4 0
nod /dev/tty1 600 0 0 c 4 1
nod /dev/ttyS0 600 0 0 c 4 64
nod /dev/ttyS1 600 0 0 c 4 65
nod /dev/null 666 0 0 c 1 3
L
# The programs with many names (BusyBox, nxapps ...): hard links here, not the
# symlinks of the root, each of which takes a page of RAM (100 names: 400 KB)
for b in busybox nxapps nxfiles hfsutil; do
  [ -f $T/bin/$b ] || continue
  names=
  for l in $(find $T/bin $T/sbin $T/usr -type l 2>/dev/null); do
    case $(readlink $l) in $b|/bin/$b) names="$names ${l#$T}"; rm $l ;; esac
  done
  mv $T/bin/$b /tmp/cpio-$b
  echo "file /bin/$b /tmp/cpio-$b 755 0 0$names" >> /tmp/cpio-dev.list
done
# (it runs gen_init_cpio from the kernel build tree: scripts/ since Linux 7.4,
# usr/ before)
G=/src/linux/scripts/gen_initramfs.sh
[ -f $G ] || G=/src/linux/usr/gen_initramfs.sh
(cd $K && $G -o "$OUT" -u $(id -u) -g $(id -g) $T /tmp/cpio-dev.list)
printf 'cpio: %d bytes\n' $(stat -c %s "$OUT")
