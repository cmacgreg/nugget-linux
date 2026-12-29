#!/bin/bash
# Usage (in container): kbuild.sh [make targets...]   CROSS defaults to Debian's m68k-linux-gnu-
set -e
cd /src/linux
# (set, even empty: no "+" on the kernel's release when src/linux is a git tree)
export LOCALVERSION=
CROSS=${CROSS:-m68k-linux-gnu-}
# NET=1: the networking build, in its own tree (macplus_net.config fragment)
# MAC68030=1: the 68030 Macs' kernel (MMU, CONFIG_MAC), with Debian's ELF gcc
# (with NET=1: mac68030_net.config over it, in kbuild-mac68030-net)
if [ -n "$MAC68030" ]; then
  O=/home/build/work/kbuild-mac68030${NET:+-net}
  CONFIGS="mac68030_defconfig${NET:+ mac68030_net.config}"
  mkdir -p $O
  regen=; [ -f $O/.config ] || regen=1
  for c in $CONFIGS; do [ arch/m68k/configs/$c -nt $O/.config ] && regen=1; done
  [ -z "$regen" ] || make O=$O ARCH=m68k CROSS_COMPILE=$CROSS $CONFIGS >/dev/null
  exec make O=$O ARCH=m68k CROSS_COMPILE=$CROSS -j$(nproc) "$@"
fi
if [ -n "$NET" ]; then V=-net; F=macplus_net.config
else V=; F=; fi
O=/home/build/work/kbuild$V
mkdir -p $O
CONFIGS="macplus_defconfig${F:+ $F}"
regen=; [ -f $O/.config ] || regen=1
for c in $CONFIGS; do [ arch/m68k/configs/$c -nt $O/.config ] && regen=1; done
if [ -n "$regen" ]; then
  make O=$O ARCH=m68k CROSS_COMPILE=$CROSS $CONFIGS >/dev/null
fi
# keep an existing .config in step with defconfig changes that matter
if ! grep -q "^CONFIG_KERNELBASE=0x1000$" $O/.config; then
  scripts/config --file $O/.config --set-val KERNELBASE 0x1000
  make O=$O ARCH=m68k CROSS_COMPILE=$CROSS olddefconfig >/dev/null
fi
if [ -n "$MACPLUS_SCC_TC" ]; then
  scripts/config --file $O/.config --set-val MACPLUS_SCC_TC $MACPLUS_SCC_TC
  make O=$O ARCH=m68k CROSS_COMPILE=$CROSS olddefconfig >/dev/null
fi
# PROF=1: the sampling profiler (/proc/pcprof), for measuring only
want=$([ -n "$PROF" ] && echo y || echo n)
if ! grep -q "^CONFIG_MACPLUS_PROF=$want" $O/.config && { [ $want = y ] || grep -q "^CONFIG_MACPLUS_PROF=y" $O/.config; }; then
  scripts/config --file $O/.config $([ $want = y ] && echo --enable || echo --disable) MACPLUS_PROF
  make O=$O ARCH=m68k CROSS_COMPILE=$CROSS olddefconfig >/dev/null
fi
make O=$O ARCH=m68k CROSS_COMPILE=$CROSS -j$(nproc) "$@"
