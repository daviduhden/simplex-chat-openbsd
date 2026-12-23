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
output=$(canonical_path TOOLCHAIN_OUTPUT "$output") || exit 1
case $output in
"$TOOLCHAIN_PREFIX" | "$TOOLCHAIN_PREFIX"/*)
    die "TOOLCHAIN_OUTPUT must not be inside TOOLCHAIN_PREFIX"
    ;;
esac
marker="$TOOLCHAIN_PREFIX/share/simplex-toolchain/validated.info"
[ -f "$marker" ] ||
    die "Missing validation marker; run validate-toolchain.sh before packaging"
runtime_digest=$(toolchain_runtime_digest "$TOOLCHAIN_PREFIX")
for expected in \
    "GHC: $GHC_VERSION" \
    "cabal-install: $CABAL_VERSION" \
    "Bootstrap GHC: $GHC_BOOTSTRAP_VERSION" \
    "OpenBSD: $TOOLCHAIN_RELEASE $TOOLCHAIN_CHANNEL" \
    "Architecture: $TOOLCHAIN_ARCH" \
    "Build-info SHA256: $(file_sha256 "$TOOLCHAIN_PREFIX/share/simplex-toolchain/build-info.txt")" \
    "Toolchain runtime SHA256: $runtime_digest"; do
    grep -Fqx "$expected" "$marker" ||
        die "Toolchain validation marker is stale or incomplete"
done
mkdir -p "$output"
name="toolchain-openbsd-$TOOLCHAIN_RELEASE-$TOOLCHAIN_CHANNEL-$TOOLCHAIN_ARCH-ghc-$GHC_VERSION-cabal-install-$CABAL_VERSION"
archive="$name.tar.gz"
lock="$output/.$name.lock"
stage="$lock/stage.$$"
cleanup_package() {
    rm -rf "$stage"
    rmdir "$lock" 2>/dev/null || true
}
trap cleanup_package EXIT
trap 'exit 1' HUP INT TERM
mkdir "$lock" 2>/dev/null || die "Output is locked: $lock"
[ ! -e "$output/$archive" ] || die "Output already exists: $output/$archive"
[ ! -e "$output/$archive.sha256" ] ||
    die "Output already exists: $output/$archive.sha256"
mkdir "$stage"
tar -czf "$stage/$archive" -C "$TOOLCHAIN_PREFIX" .
(
    cd "$stage" || exit 1
    sha256 "$archive" >"$archive.sha256"
)
mv "$stage/$archive" "$output/$archive"
if ! mv "$stage/$archive.sha256" "$output/$archive.sha256"; then
    rm -f "$output/$archive"
    die "Failed to publish toolchain checksum manifest"
fi
rmdir "$stage"
rmdir "$lock"
trap - EXIT HUP INT TERM

printf '%s\n' "$output/$archive"
printf '%s\n' "$output/$archive.sha256"
