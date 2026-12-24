#!/bin/sh
set -eu

# Prepare the pinned GHC 9.14.2 and cabal-install 3.16.1.0 source trees and
# bootstrap dependency cache for the selected OpenBSD channel and architecture.
# The script validates the local OpenBSD 9.10.3 bootstrap compiler and delegates
# archive verification, extraction, and zero-offset patch replay to
# scripts/prepare-toolchain.pl.

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=scripts/toolchain-common.sh
. "$script_dir/toolchain-common.sh"

toolchain_env
require_openbsd_user
toolchain_target
clean_toolchain_env
for tool in perl python3 tar patch mktemp dos2unix gzip xz ftp; do
    require_tool "$tool"
done
check_bootstrap_ghc
source_tree="$TOOLCHAIN_WORKDIR/source"
[ ! -e "$source_tree" ] && [ ! -L "$source_tree" ] ||
    die "Prepared source tree already exists: $source_tree"
rm -f "$TOOLCHAIN_WORKDIR/prepared.info"
mkdir -p "$TOOLCHAIN_WORKDIR" "$TOOLCHAIN_CACHE"
tmpdir=$(mktemp -d "$TOOLCHAIN_WORKDIR/tmp.XXXXXXXX") ||
    die "Cannot create temporary work directory"
prepared_tmp="$TOOLCHAIN_WORKDIR/.prepared.info.$$"
cleanup_tmp() {
    rm -rf "$tmpdir"
    rm -f "$prepared_tmp"
}
trap cleanup_tmp EXIT
trap 'exit 1' HUP INT TERM
TMPDIR=$tmpdir
export TMPDIR

SOURCE_OFFLINE=$TOOLCHAIN_OFFLINE
export SOURCE_OFFLINE
perl "$script_dir/prepare-toolchain.pl" \
    "$source_tree" "$TOOLCHAIN_CACHE" "$TOOLCHAIN_CHANNEL" "$TOOLCHAIN_ARCH"

cat >"$prepared_tmp" <<EOF
GHC: $GHC_VERSION
cabal-install: $CABAL_VERSION
Bootstrap GHC: $GHC_BOOTSTRAP_VERSION
OpenBSD: $TOOLCHAIN_RELEASE $TOOLCHAIN_CHANNEL
Architecture: $TOOLCHAIN_ARCH
EOF
mv "$prepared_tmp" "$TOOLCHAIN_WORKDIR/prepared.info"
rm -rf "$tmpdir"
trap - EXIT HUP INT TERM

printf 'Prepared toolchain sources in %s\n' "$source_tree"
