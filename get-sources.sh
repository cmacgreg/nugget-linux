#!/bin/bash
# The third-party sources, fetched into the places the build expects, with our
# patches applied (README, Building, step 2):
#   src/linux              mainline Linux + patches/linux-7.4-macplus.patch
#   desktop/microwindows   Microwindows + desktop/microwindows.patch
#   hfs/hfsutils-3.2.6     hfsutils + hfs/hfsutils.patch
# A tree that's there already is left alone: remove it to have it again.
# (BusyBox and uClibc-ng the build downloads itself.)
# Needs git, wget and patch: the build image has them (README).
set -e
cd "$(dirname "$0")"
TOP=$PWD

# fetch DIR URL REF PATCH: one commit (a tag, or a full hash) of a git tree,
# patched. Made beside DIR and moved there last, so a DIR is a finished one.
fetch() {
  [ -e "$1" ] && { echo "$1: there already"; return; }
  echo "$1: $3 from $2"
  rm -rf "$1.new"
  git init -q "$1.new"
  git -C "$1.new" fetch -q --depth 1 "$2" "$3"
  git -C "$1.new" -c advice.detachedHead=false checkout -q FETCH_HEAD
  git -C "$1.new" apply --whitespace=nowarn "$TOP/$4"
  mv "$1.new" "$1"
}

mkdir -p src hfs/download
fetch src/linux https://github.com/torvalds/linux refs/tags/v7.4-rc7 patches/linux-7.4-macplus.patch
fetch desktop/microwindows https://github.com/ghaerr/microwindows \
  3b20527696f29ddd6726f291400895a034fbec0a desktop/microwindows.patch

H=hfs/hfsutils-3.2.6
if [ -e $H ]; then
  echo "$H: there already"
else
  T=hfs/download/hfsutils_3.2.6.orig.tar.gz
  U=http://deb.debian.org/debian/pool/main/h/hfsutils/hfsutils_3.2.6.orig.tar.gz
  echo "$H: from $U"
  [ -f $T ] || { wget -q -O $T.new $U && mv $T.new $T; }
  echo "bc9d22d6d252b920ec9cdf18e00b7655a6189b3f34f42e58d5bb152957289840  $T" | sha256sum -c --quiet
  rm -rf $H.new && mkdir $H.new
  tar -xzf $T -C $H.new --strip-components=1
  patch -s -p1 -d $H.new < hfs/hfsutils.patch
  mv $H.new $H
fi
