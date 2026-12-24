#!/bin/sh
set -eu
umask 022

# Experimental OpenBSD pkg_create helper for a verified runtime variant.
#
# Usage: scripts/package-openbsd.sh VARIANT_DIR OUTPUT_DIR
#
# This helper is intentionally separate from release publication. It verifies
# the variant checksum manifest, stages the runtime tree with absolute /usr/local
# and /etc/rc.d paths, creates a packing list with conflict metadata, and calls
# the base-system pkg_create(1). Native install, upgrade, conflict, and
# uninstall tests are still required before treating these packages as
# production artifacts.

if [ "$#" -ne 2 ]; then
    echo "Usage: $0 VARIANT_DIR OUTPUT_DIR" >&2
    exit 2
fi
[ "$(uname -s)" = OpenBSD ] || {
    echo "pkg_create packaging requires OpenBSD" >&2
    exit 1
}
require_tool() {
    command -v "$1" >/dev/null 2>&1 || {
        echo "Missing required tool: $1" >&2
        exit 1
    }
}
for tool in sha256 tar pkg_create install awk find sort mktemp tr; do
    require_tool "$tool"
done
[ -d "$1" ] && [ ! -L "$1" ] || {
    echo "Missing variant directory: $1" >&2
    exit 1
}
variant=$(CDPATH='' cd -- "$1" && pwd -P)
mkdir -p "$2"
output=$(CDPATH='' cd -- "$2" && pwd -P)
name=$(basename "$variant")
case $name in
simplex-[0-9]*.[0-9]*.[0-9]*.[0-9]*-openbsd-[0-9]*.[0-9]*-*-*-sqlite | \
simplex-[0-9]*.[0-9]*.[0-9]*.[0-9]*-openbsd-[0-9]*.[0-9]*-*-*-postgresql) ;;
*)
    echo "Unexpected variant directory name: $name" >&2
    exit 1
    ;;
esac
(
    cd "$variant" || exit 1
    set -- ./*.sha256
    [ "$#" -eq 1 ] && [ -f "$1" ] && [ ! -L "$1" ] || {
        echo "Expected exactly one checksum manifest in $variant" >&2
        exit 1
    }
    sha256 -C "$(basename "$1")" ./*.tar.gz
)
runtime="$variant/$name.tar.gz"
[ -f "$runtime" ] && [ ! -L "$runtime" ] || {
    echo "Missing runtime archive: $runtime" >&2
    exit 1
}
work=$(mktemp -d "${TMPDIR:-/tmp}/simplex-pkg.XXXXXXXX") || {
    echo "Cannot create packaging work directory" >&2
    exit 1
}
pkgdir=
published_archive=
lock=
lock_owned=0
cleanup() {
    [ -z "$published_archive" ] ||
        rm -f "$published_archive" "$published_archive.sha256"
    rm -rf "$work"
    [ -z "$pkgdir" ] || rm -rf "$pkgdir"
    if [ "$lock_owned" -eq 1 ]; then
        rmdir "$lock" 2>/dev/null || true
    fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
validate_runtime_archive() {
    archive=$1
    members="$work/runtime-members"
    verbose="$work/runtime-verbose"
    if ! tar -tzf "$archive" >"$members"; then
        echo "Cannot list runtime archive: $archive" >&2
        exit 1
    fi
    if ! awk '
        { name = $0
          if (name == "." || name == "./") next
          if (name ~ /^\// || name ~ /\/\// || name ~ /[[:cntrl:]]/) exit 1
          while (sub(/^\.\//, "", name)) {}
          if (name == "") exit 1
          sub(/\/$/, "", name)
          if (name == "") exit 1
          count = split(name, parts, "/")
          for (i = 1; i <= count; i++) {
            if (parts[i] == "" || parts[i] == "." || parts[i] == "..") exit 1
          }
          if (seen[name]++) exit 1
        }
        END { if (NR == 0) exit 1 }' "$members"; then
        echo "Unsafe or duplicate path in runtime archive: $archive" >&2
        exit 1
    fi
    if ! tar -tvzf "$archive" >"$verbose"; then
        echo "Cannot inspect runtime archive metadata: $archive" >&2
        exit 1
    fi
    if ! awk '
        { mode = $1
          if (mode !~ /^[-d][rwx-]{9}$/) exit 1
          if (mode ~ /[sStT]/) exit 1
          if (substr(mode, 6, 1) == "w" || substr(mode, 9, 1) == "w") exit 1
        }
        END { if (NR == 0) exit 1 }' "$verbose"; then
        echo "Unsafe type or mode in runtime archive: $archive" >&2
        exit 1
    fi
}
validate_runtime_archive "$runtime"
rest=${name#simplex-}
version=${rest%%-openbsd-*}
release_part=${rest#*-openbsd-}
release=${release_part%%-*}
tail=${release_part#*-}
channel=${tail%%-*}
tail=${tail#*-}
arch=${tail%%-*}
backend=${tail#*-}
case $release in
[0-9]*.[0-9]*) ;;
*) echo "Unsupported release in variant name: $release" >&2; exit 1 ;;
esac
case $channel in
stable | current) ;;
*) echo "Unsupported channel in variant name: $channel" >&2; exit 1 ;;
esac
case $arch in
amd64 | arm64) ;;
*) echo "Unsupported architecture in variant name: $arch" >&2; exit 1 ;;
esac
case $backend in
sqlite | postgresql) ;;
*) echo "Unsupported backend in variant name: $backend" >&2; exit 1 ;;
esac
release_tag=$(printf '%s' "$release" | tr -d '.')
case $release_tag in
'' | *[!0-9]*) echo "Unsupported release tag: $release" >&2; exit 1 ;;
esac
pkgname="simplex-openbsd-${version}-obsd${release_tag}-${channel}-${arch}-${backend}"
case $pkgname in
*[!A-Za-z0-9._+-]* | *%) echo "Invalid package name: $pkgname" >&2; exit 1 ;;
esac
mkdir -p "$work/runtime" "$work/root/usr/local" "$work/root/etc"
tar -xzf "$runtime" -C "$work/runtime"
for path in bin/simplex-chat bin/smp-server bin/xftp-server \
    man/man1/simplex-chat.1 man/man1/smp-server.1 man/man1/xftp-server.1 \
    rc.d/smp_server rc.d/xftp_server share/simplex/build-info.txt \
    share/simplex/licenses.txt share/simplex/LICENSE.haskell-openbsd; do
    [ -e "$work/runtime/$path" ] && [ ! -L "$work/runtime/$path" ] || {
        echo "Missing runtime member: $path" >&2
        exit 1
    }
done
install -d -m 755 "$work/root/usr/local" "$work/root/usr/local/bin" \
    "$work/root/usr/local/man" "$work/root/usr/local/share" \
    "$work/root/etc/rc.d"
cp -R "$work/runtime/bin" "$work/root/usr/local/"
cp -R "$work/runtime/man" "$work/root/usr/local/"
cp -R "$work/runtime/share" "$work/root/usr/local/"
cp "$work/runtime/rc.d/smp_server" "$work/runtime/rc.d/xftp_server" \
    "$work/root/etc/rc.d/"
chmod 755 "$work/root/usr/local/bin/"* "$work/root/etc/rc.d/"*
case $backend in
sqlite) conflict_pattern="simplex-openbsd-*-postgresql" ;;
postgresql) conflict_pattern="simplex-openbsd-*-sqlite" ;;
esac
metadata_arch=$(awk -F ': ' '$1 == "Architecture" { print $2 }' \
    "$work/runtime/share/simplex/build-info.txt")
case $metadata_arch in
amd64) pkg_arch=amd64 ;;
arm64) pkg_arch=aarch64 ;;
*) echo "Unsupported architecture: $metadata_arch" >&2; exit 1 ;;
esac
[ "$metadata_arch" = "$arch" ] || {
    echo "Variant name architecture $arch disagrees with metadata $metadata_arch" >&2
    exit 1
}
pkgpath="net/simplex-openbsd"
comment="SimpleX Chat and SimpleXMQ OpenBSD $backend variant"
description="SimpleX Chat terminal client and SMP/XFTP servers for OpenBSD ($backend storage variant)."
plist="$work/PLIST"
{
    echo "@comment $comment"
    echo "@conflict $conflict_pattern"
    echo "@cwd /usr/local"
    (cd "$work/root/usr/local" && find . -mindepth 1 -print | LC_ALL=C sort) |
        while IFS= read -r entry; do
            entry=${entry#./}
            if [ -d "$work/root/usr/local/$entry" ]; then
                printf '%s/\n' "$entry"
            else
                printf '%s\n' "$entry"
            fi
        done
    echo "@cwd /etc"
    (cd "$work/root/etc" && find . -mindepth 1 -print | LC_ALL=C sort) |
        while IFS= read -r entry; do
            entry=${entry#./}
            if [ -d "$work/root/etc/$entry" ]; then
                printf '%s/\n' "$entry"
            else
                printf '%s\n' "$entry"
            fi
        done
} >"$plist"
desc="$work/DESCR"
printf '%s\n' "$description" >"$desc"
lock="$output/.$pkgname.lock"
if ! mkdir "$lock" 2>/dev/null; then
    echo "Output is locked: $lock" >&2
    exit 1
fi
lock_owned=1
[ ! -e "$output/$pkgname.tgz" ] && [ ! -L "$output/$pkgname.tgz" ] || {
    echo "Output package already exists: $output/$pkgname.tgz" >&2
    exit 1
}
[ ! -e "$output/$pkgname.tgz.sha256" ] &&
    [ ! -L "$output/$pkgname.tgz.sha256" ] || {
    echo "Output checksum manifest already exists: $output/$pkgname.tgz.sha256" >&2
    exit 1
}
pkgdir=$(mktemp -d "$output/.$pkgname.stage.XXXXXX") || {
    echo "Cannot create package staging directory in $output" >&2
    exit 1
}
(
    cd "$pkgdir" || exit 1
    pkg_create -B "$work/root" -A "$pkg_arch" -L /usr/local -p /usr/local \
        -D "COMMENT=$comment" -D "FULLPKGNAME=$pkgname" \
        -D "FULLPKGPATH=$pkgpath" -d "$desc" -f "$plist" "$pkgname.tgz"
    [ -f "$pkgname.tgz" ] || {
        echo "pkg_create did not create $pkgname.tgz" >&2
        exit 1
    }
    sha256 "$pkgname.tgz" >"$pkgname.tgz.sha256"
)
published_archive="$output/$pkgname.tgz"
mv "$pkgdir/$pkgname.tgz" "$output/$pkgname.tgz"
if ! mv "$pkgdir/$pkgname.tgz.sha256" "$output/$pkgname.tgz.sha256"; then
    rm -f "$output/$pkgname.tgz"
    published_archive=
    echo "Failed to publish package checksum manifest" >&2
    exit 1
fi
published_archive=
rm -rf "$pkgdir"
pkgdir=
rmdir "$lock"
lock_owned=0
printf '%s\n' "$output/$pkgname.tgz"
printf '%s\n' "$output/$pkgname.tgz.sha256"
