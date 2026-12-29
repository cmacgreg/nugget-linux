#!/bin/bash
# The third-party sources, fetched into the places the build expects, with our
# patches applied (README, Building, step 2):
#   src/linux              mainline Linux + patches/linux-7.4-macplus.patch
#   desktop/microwindows   Microwindows + desktop/microwindows.patch
#   hfs/hfsutils-3.2.6     hfsutils + hfs/hfsutils.patch
#   src/e2fsprogs          e2fsck 1.41.14, for the PowerBook 170's set
#   src/pdisk              NetBSD's pdisk, for the same (Mac partition maps)
# A tree that's there already is left alone: remove it to have it again.
# (BusyBox and uClibc-ng the build downloads itself.)
# Needs git, wget and patch: the build image has them (README).
set -e
cd "$(dirname "$0")"
TOP=$PWD

# fetch DIR URL REF [PATCH [SUBDIR]]: one commit (a tag, or a full hash) of a git
# tree, patched; with SUBDIR, only that directory of it. Made beside DIR and
# moved there last, so a DIR is a finished one.
fetch() {
  [ -e "$1" ] && { echo "$1: there already"; return; }
  echo "$1: $3 from $2"
  rm -rf "$1.new"
  git init -q "$1.new"
  if [ -n "${5:-}" ]; then	# (files are fetched as they're checked out)
    git -C "$1.new" remote add origin "$2"
    git -C "$1.new" config remote.origin.promisor true
    git -C "$1.new" config remote.origin.partialclonefilter blob:none
    git -C "$1.new" sparse-checkout set "$5"
    git -C "$1.new" fetch -q --depth 1 --filter=blob:none origin "$3"
  else
    git -C "$1.new" fetch -q --depth 1 "$2" "$3"
  fi
  git -C "$1.new" -c advice.detachedHead=false checkout -q FETCH_HEAD
  [ -z "${4:-}" ] || git -C "$1.new" apply --whitespace=nowarn "$TOP/$4"
  mv "$1.new" "$1"
}

mkdir -p src hfs/download
fetch src/linux https://github.com/torvalds/linux refs/tags/v7.4-rc7 patches/linux-7.4-macplus.patch
fetch desktop/microwindows https://github.com/ghaerr/microwindows \
  3b20527696f29ddd6726f291400895a034fbec0a desktop/microwindows.patch
# (the tag v1.41.14, by its commit)
fetch src/e2fsprogs https://github.com/tytso/e2fsprogs \
  7267e3d3fdbc911477bfd7fb8bb5232252168d0a
fetch src/pdisk https://github.com/NetBSD/src \
  46c274d634f4b3bf75df819a65dfbd95ce10d323 "" external/bsd/pdisk/dist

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
