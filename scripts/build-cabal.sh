#!/bin/sh
set -eu

# Build cabal-install 3.16.1.0 from the prepared pinned source tree and its
# prepopulated bootstrap tarballs, using only the newly built GHC 9.14.2 in the
# private toolchain prefix. Install the resulting cabal executable and manual
# page into that prefix.

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=scripts/toolchain-common.sh
. "$script_dir/toolchain-common.sh"

toolchain_env
require_openbsd_user
toolchain_target
clean_toolchain_env
for tool in python3 install; do
    require_tool "$tool"
done
check_toolchain_tools

source_tree="$TOOLCHAIN_WORKDIR/source/cabal-install"
[ -d "$source_tree" ] ||
    die "Missing prepared cabal-install source tree; run bootstrap-toolchain.sh first"
[ -f "$source_tree/bootstrap/openbsd.json" ] ||
    die "Missing OpenBSD cabal-install bootstrap plan"
[ -f "$source_tree/bootstrap/bootstrap.py" ] ||
    die "Missing cabal-install bootstrap script"

tarballs="$source_tree/_build/tarballs"
[ -d "$tarballs" ] || die "Missing prepared bootstrap tarballs: $tarballs"
missing=
while IFS= read -r destination; do
    case $destination in
    cabal-install/*)
        name=${destination#cabal-install/}
        [ -f "$tarballs/$name" ] || missing="$missing $name"
        ;;
    esac
done <"$script_dir/../sources/bootstrap.tsv"
[ -z "$missing" ] || die "Missing cabal-install bootstrap tarballs:$missing"

cd "$source_tree"
TMPDIR=$TOOLCHAIN_WORKDIR/tmp
mkdir -p "$TMPDIR"
export TMPDIR
PATH="$TOOLCHAIN_PREFIX/bin:$PATH"
export PATH

http_proxy=http://127.0.0.1:9 https_proxy=http://127.0.0.1:9 \
    HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 \
    python3 bootstrap/bootstrap.py \
    -w "$TOOLCHAIN_PREFIX/bin/ghc" \
    -d bootstrap/openbsd.json \
    --no-archive \
    -j "$CABAL_BUILD_JOBS"

built_cabal="$source_tree/_build/bin/cabal"
[ -x "$built_cabal" ] || die "Missing built cabal executable: $built_cabal"
built_version=$("$built_cabal" --numeric-version)
[ "$built_version" = "$CABAL_VERSION" ] ||
    die "Built cabal-install $CABAL_VERSION expected, found $built_version"

mkdir -p "$TOOLCHAIN_PREFIX/bin" "$TOOLCHAIN_PREFIX/man/man1"
install -m 755 "$built_cabal" "$TOOLCHAIN_PREFIX/bin/cabal"
manpage="$TOOLCHAIN_WORKDIR/cabal.1"
"$TOOLCHAIN_PREFIX/bin/cabal" man --raw >"$manpage"
[ -s "$manpage" ] || die "cabal man --raw produced an empty manual page"
install -m 644 "$manpage" "$TOOLCHAIN_PREFIX/man/man1/cabal.1"
rm -f "$manpage"

check_toolchain_tools

if [ "$KEEP_BUILD_DIR" -eq 0 ]; then
    case $source_tree in
    "$TOOLCHAIN_WORKDIR"/source/cabal-install) rm -rf "$source_tree" ;;
    *) die "Refusing to remove unexpected source path: $source_tree" ;;
    esac
fi

printf 'Installed cabal-install %s into %s\n' "$CABAL_VERSION" "$TOOLCHAIN_PREFIX"
