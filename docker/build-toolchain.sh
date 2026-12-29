#!/bin/bash
# Runs inside the macplus-build container.
#   build-toolchain.sh            the Mac Plus's: m68k uClinux, FLAT, soft float
#   MAC68030=1 build-toolchain.sh    the 68030 Macs': m68k Linux with the MMU,
#                                 ELF, 68030 with the 68882 (hard float)
# LIBC=musl (MAC68030 only) builds musl instead of uClibc-ng.
set -e
mkdir -p ~/src
if [ -n "$MAC68030" ]; then
  LIBC=${LIBC:-uclibc}
  case $LIBC in
    uclibc) SAMPLE=m68k-unknown-linux-gnu; LIBCFG='CT_LIBC_UCLIBC_NG=y' ;;
    musl)   SAMPLE=m68k-unknown-linux-gnu; LIBCFG='CT_LIBC_MUSL=y' ;;
    *) echo "LIBC=uclibc|musl"; exit 1 ;;
  esac
  mkdir -p ~/work/toolchain-mac68030-$LIBC && cd ~/work/toolchain-mac68030-$LIBC
  rm -rf .build .config
  ct-ng $SAMPLE
  cat >> .config <<CFG
CT_ARCH_CPU="68030"
CT_TARGET_VENDOR="mac68030"
CT_ARCH_USE_MMU=y
CT_ARCH_BINFMT_ELF=y
# CT_ARCH_BINFMT_FLAT is not set
CT_ARCH_FLOAT_HW=y
# CT_ARCH_FLOAT_SW is not set
CT_ARCH_FLOAT="hard"
# CT_LIBC_GLIBC is not set
$LIBCFG
CT_LINUX_VERSION="7.1"
CT_LOCAL_TARBALLS_DIR="\${HOME}/src"
CT_SAVE_TARBALLS=y
CT_LOG_PROGRESS_BAR=n
CT_PATCH_BUNDLED_LOCAL=y
CT_LOCAL_PATCH_DIR="/scripts/patches"
CFG
  ct-ng olddefconfig
  grep -E '^CT_(ARCH_FLOAT|ARCH_CPU|ARCH_BINFMT|ARCH_USE_MMU|TARGET_VENDOR|GCC_VERSION|UCLIBC_NG_VERSION|MUSL_VERSION|LINUX_VERSION|LIBC_[A-Z_]*=y|TARGET=)' .config
  grep -q '^CT_ARCH_BINFMT_ELF=y' .config || { echo "ELF not selected"; exit 1; }
  grep -q '^CT_ARCH_USE_MMU=y' .config || { echo "MMU off"; exit 1; }
  grep -q '^CT_ARCH_FLOAT_HW=y' .config || { echo "not hard float"; exit 1; }
  exec ct-ng build.$(nproc)
fi
mkdir -p ~/work/toolchain && cd ~/work/toolchain
rm -rf .build .config
ct-ng m68k-unknown-uclinux-uclibc
cat >> .config <<'CFG'
CT_ARCH_CPU="68000"
CT_TARGET_VENDOR="macplus"
# CT_ARCH_USE_MMU is not set
# CT_ARCH_BINFMT_ELF is not set
CT_ARCH_BINFMT_FLAT=y
CT_ARCH_FLOAT_SW=y
# CT_ARCH_FLOAT_HW is not set
CT_ARCH_FLOAT="soft"
CT_TARGET_CFLAGS="-msep-data"
CT_LOCAL_TARBALLS_DIR="${HOME}/src"
CT_SAVE_TARBALLS=y
CT_LOG_PROGRESS_BAR=n
CT_PATCH_BUNDLED_LOCAL=y
CT_LOCAL_PATCH_DIR="/scripts/patches"
CFG
ct-ng olddefconfig
grep -E '^CT_(ARCH_FLOAT|ARCH_CPU|ARCH_BINFMT|ARCH_USE_MMU|TARGET_VENDOR|GCC_VERSION|UCLIBC_NG_VERSION|TARGET=)|^# CT_ARCH_USE_MMU' .config
grep -q '^CT_ARCH_BINFMT_FLAT=y' .config || { echo "FLAT not selected"; exit 1; }
grep -q '^CT_ARCH_USE_MMU=y' .config && { echo "MMU still on"; exit 1; }
grep -q '^CT_ARCH_FLOAT_SW=y' .config || { echo "not soft float"; exit 1; }
ct-ng build.$(nproc)
