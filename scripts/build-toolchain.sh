#!/bin/sh
set -eu

# Build the isolated GHC 9.14.2 and cabal-install 3.16.1.0 toolchain into
# TOOLCHAIN_PREFIX. Source preparation happens first; GHC and cabal-install are
# then built in order from the prepared trees, and self-describing metadata is
# stored under share/simplex-toolchain inside the prefix.

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=scripts/toolchain-common.sh
. "$script_dir/toolchain-common.sh"

toolchain_env
require_openbsd_user
toolchain_target
clean_toolchain_env
project=$(dirname "$script_dir")

sh "$script_dir/bootstrap-toolchain.sh"
sh "$script_dir/build-ghc.sh"
sh "$script_dir/build-cabal.sh"

check_toolchain_tools
metadata="$TOOLCHAIN_PREFIX/share/simplex-toolchain"
mkdir -p "$metadata/patches"
ghc_sha=$(awk -F '\t' '$1 == "ghc" { print $2 }' "$project/sources/ghc.tsv")
[ -n "$ghc_sha" ] || die "Missing GHC source record in sources/ghc.tsv"
cabal_commit=$(awk -F '\t' '
    $1 == "cabal-install" {
        commit = $3
        sub(/.*\//, "", commit)
        print commit
    }' "$project/sources/cabal-install.tsv")
[ "${#cabal_commit}" -eq 40 ] ||
    die "Invalid cabal-install source commit: $cabal_commit"
case $cabal_commit in
*[!0-9a-f]*) die "Invalid cabal-install source commit: $cabal_commit" ;;
esac
cabal_hash=$(awk -F '\t' '$1 == "cabal-install" { print $2 }' \
    "$project/sources/cabal-install.tsv")
[ -n "$cabal_hash" ] || die "Invalid cabal-install source digest"

cat >"$metadata/build-info.txt" <<EOF
Toolchain: simplex-chat-openbsd
GHC: $GHC_VERSION
cabal-install: $CABAL_VERSION
Bootstrap GHC: $GHC_BOOTSTRAP_VERSION
OpenBSD: $TOOLCHAIN_RELEASE $TOOLCHAIN_CHANNEL
Architecture: $TOOLCHAIN_ARCH
Kernel: $kernel_line
GHC source SHA256: $ghc_sha
cabal-install source SHA256: $cabal_hash
cabal-install commit: $cabal_commit
EOF

cp "$project/sources/ghc.tsv" "$project/sources/cabal-install.tsv" \
    "$project/sources/bootstrap.tsv" "$project/sources/toolchain.tsv" \
    "$project/sources/cabal-install.openbsd.json" "$metadata/"
cp -R "$project/patches/ghc/common" "$metadata/patches/ghc-common"
cp -R "$project/patches/cabal-install/common" \
    "$metadata/patches/cabal-install-common"

if [ "$KEEP_BUILD_DIR" -eq 0 ]; then
    case $TOOLCHAIN_WORKDIR/source in
    "$TOOLCHAIN_WORKDIR"/source)
        if [ -d "$TOOLCHAIN_WORKDIR/source" ]; then
            rm -rf "$TOOLCHAIN_WORKDIR/source"
        fi
        ;;
    *) die "Refusing to remove unexpected source path" ;;
    esac
fi

printf 'Built toolchain %s with GHC %s and cabal-install %s in %s\n' \
    "$TOOLCHAIN_CHANNEL/$TOOLCHAIN_ARCH" "$GHC_VERSION" "$CABAL_VERSION" \
    "$TOOLCHAIN_PREFIX"
