#!/bin/sh
set -eu

# Package a validated private toolchain prefix as a compressed tar archive with
# an OpenBSD sha256(1) manifest. The extracted archive can be placed under any
# directory: the GHC bin/ and lib/ directories are siblings with relative
# symlinks and no wrapper paths tied to the build location.

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=scripts/toolchain-common.sh
. "$script_dir/toolchain-common.sh"

toolchain_env
require_openbsd_user
toolchain_target
clean_toolchain_env
require_tool sha256
check_toolchain_tools

[ -f "$TOOLCHAIN_PREFIX/share/simplex-toolchain/build-info.txt" ] ||
    die "Missing toolchain metadata; run build-toolchain.sh first"

output=${TOOLCHAIN_OUTPUT:-$TOOLCHAIN_WORKDIR/output}
require_absolute_path TOOLCHAIN_OUTPUT "$output"
mkdir -p "$output"
name="toolchain-openbsd-$TOOLCHAIN_RELEASE-$TOOLCHAIN_CHANNEL-$TOOLCHAIN_ARCH-ghc-$GHC_VERSION-cabal-install-$CABAL_VERSION"
archive="$name.tar.gz"
[ ! -e "$output/$archive" ] || die "Output already exists: $output/$archive"
[ ! -e "$output/$archive.sha256" ] ||
    die "Output already exists: $output/$archive.sha256"
stage="$output/.$name.stage.$$"
trap 'rm -rf "$stage"' EXIT HUP INT TERM
mkdir "$stage"
tar -czf "$stage/$archive" -C "$TOOLCHAIN_PREFIX" .
(
    cd "$stage"
    sha256 "$archive" >"$archive.sha256"
)
mv "$stage/$archive" "$output/$archive"
mv "$stage/$archive.sha256" "$output/$archive.sha256"
rmdir "$stage"
trap - EXIT HUP INT TERM

printf '%s\n' "$output/$archive"
printf '%s\n' "$output/$archive.sha256"
