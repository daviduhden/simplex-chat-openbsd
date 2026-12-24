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
require_tool mktemp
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
stage=
lock_owned=0
archive_published=0
cleanup_package() {
    if [ "$archive_published" -eq 1 ]; then
        rm -f "$output/$archive" "$output/$archive.sha256"
    fi
    if [ -n "$stage" ]; then
        rm -rf "$stage"
    fi
    if [ "$lock_owned" -eq 1 ]; then
        rmdir "$lock" 2>/dev/null || true
    fi
}
trap cleanup_package EXIT
trap 'exit 1' HUP INT TERM
if ! mkdir "$lock" 2>/dev/null; then
    die "Output is locked: $lock"
fi
lock_owned=1
[ ! -e "$output/$archive" ] && [ ! -L "$output/$archive" ] ||
    die "Output already exists: $output/$archive"
[ ! -e "$output/$archive.sha256" ] && [ ! -L "$output/$archive.sha256" ] ||
    die "Output already exists: $output/$archive.sha256"
stage=$(mktemp -d "$lock/stage.XXXXXXXX") ||
    die "Cannot create packaging staging directory in $lock"
tar -czf "$stage/$archive" -C "$TOOLCHAIN_PREFIX" .
(
    cd "$stage" || exit 1
    sha256 "$archive" >"$archive.sha256"
)
mv "$stage/$archive" "$output/$archive"
archive_published=1
if ! mv "$stage/$archive.sha256" "$output/$archive.sha256"; then
    rm -f "$output/$archive"
    archive_published=0
    die "Failed to publish toolchain checksum manifest"
fi
archive_published=0
rmdir "$stage"
stage=
rmdir "$lock"
lock_owned=0
trap - EXIT HUP INT TERM

printf '%s\n' "$output/$archive"
printf '%s\n' "$output/$archive.sha256"
