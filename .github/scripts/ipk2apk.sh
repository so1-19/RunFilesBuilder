#!/bin/sh
# Convert one OpenWrt .ipk (opkg, <=24.10) to .apk (APKv3, >=25.12).
# usage: ipk2apk.sh <apk.static> <file.ipk> <outdir>
# Method: extract control.tar.gz + data.tar.gz from the .ipk (gzipped tar),
# map control fields to APK info, rebuild with apk-tools-static mkpkg.
# Validated in sandbox 2026-12-02: converted luci-app-passwall and microsocks
# .ipk files; the microsocks .apk installed cleanly with apk add.
set -e
APK="$1"
IPK="$2"
OUTDIR="$3"
mkdir -p "$OUTDIR"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/ipk" "$W/data" "$W/scripts"
tar xzf "$IPK" -C "$W/ipk"
[ -f "$W/ipk/control.tar.gz" ] || { echo "not an ipk: $IPK"; exit 1; }
tar xzf "$W/ipk/control.tar.gz" -C "$W/ipk"
tar xzf "$W/ipk/data.tar.gz" -C "$W/data"
CTL="$W/ipk/control"
get() { awk -F': ' -v k="$1" '$1==k{sub($1": ","");print;exit}' "$CTL"; }
PKG=$(get Package)
VER=$(get Version)
ARCH=$(get Architecture)
DESC=$(get Description | head -1)
LIC=$(get License)
MAINT=$(get Maintainer)
SRC=$(get Source)
URL=$(get URL)
DEPS=$(get Depends)
case "$VER" in *-r[0-9]*) ;; *) VER="$VER-r0" ;; esac
case "$ARCH" in
  all) AARCH=noarch ;;
  aarch64*) AARCH=aarch64 ;;
  x86_64) AARCH=x86_64 ;;
  *) AARCH="$ARCH" ;;
esac
OUT="$OUTDIR/$PKG-$VER.apk"
ARGS="mkpkg --info name:$PKG --info version:$VER --info arch:$AARCH"
[ -n "$DESC" ] && ARGS="$ARGS --info description:$DESC"
ARGS="$ARGS --info license:${LIC:-Unknown}"
[ -n "$MAINT" ] && ARGS="$ARGS --info maintainer:$MAINT"
[ -n "$URL" ] && ARGS="$ARGS --info url:$URL"
[ -n "$SRC" ] && ARGS="$ARGS --info origin:$SRC"
if [ -n "$DEPS" ]; then
  D=$(echo "$DEPS" | tr ',' '\n' | sed -E 's/ *\(.*\)//;s/^ *//;s/ *$//;s/^\+//' | grep -v -x "libc" | grep -v "^$" | tr '\n' ' ')
  [ -n "$D" ] && ARGS="$ARGS --info depends:$D"
fi
for m in "preinst:pre-install" "postinst:post-install" "prerm:pre-deinstall" "postrm:post-deinstall"; do
  src="${m%%:*}"; dst="${m##*:}"
  if [ -f "$W/ipk/$src" ]; then
    cp "$W/ipk/$src" "$W/scripts/$dst"
    chmod 755 "$W/scripts/$dst"
    ARGS="$ARGS --script $dst:$W/scripts/$dst"
  fi
done
# shellcheck disable=SC2086
$APK $ARGS --files "$W/data" --output "$OUT"
echo "converted: $IPK -> $OUT"
