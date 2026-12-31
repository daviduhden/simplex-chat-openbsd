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
check_ghc_tool
check_prepared_info
lock="$TOOLCHAIN_PREFIX.lock"
mkdir "$lock" 2>/dev/null || die "Toolchain prefix is locked: $lock"
bin_tmp=
man_tmp=
manpage=
cleanup_install() {
    [ -z "$bin_tmp" ] || rm -f "$bin_tmp"
    [ -z "$man_tmp" ] || rm -f "$man_tmp"
    [ -z "$manpage" ] || rm -f "$manpage"
    rmdir "$lock" 2>/dev/null || true
}
trap cleanup_install EXIT
trap 'exit 1' HUP INT TERM

source_tree="$TOOLCHAIN_WORKDIR/source/cabal-install"
[ -d "$source_tree" ] ||
    die "Missing prepared cabal-install source tree; run bootstrap-toolchain.sh first"
[ -f "$source_tree/bootstrap/openbsd.json" ] ||
    die "Missing OpenBSD cabal-install bootstrap plan"
[ -f "$source_tree/bootstrap/bootstrap.py" ] ||
    die "Missing cabal-install bootstrap script"
build_home="$TOOLCHAIN_WORKDIR/home"
mkdir -p "$build_home" || die "Cannot create isolated build home: $build_home"
HOME=$build_home
export HOME

tarballs="$source_tree/_build/tarballs"
verify_bootstrap_tarballs cabal-install "$tarballs"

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
verify_bootstrap_tarballs cabal-install "$tarballs"

built_cabal="$source_tree/_build/bin/cabal"
[ -x "$built_cabal" ] || die "Missing built cabal executable: $built_cabal"
built_version=$("$built_cabal" --numeric-version)
[ "$built_version" = "$CABAL_VERSION" ] ||
    die "Built cabal-install $CABAL_VERSION expected, found $built_version"

mkdir -p "$TOOLCHAIN_PREFIX/bin" "$TOOLCHAIN_PREFIX/man/man1"
manpage="$TOOLCHAIN_WORKDIR/cabal.1"
rm -f "$manpage"
"$built_cabal" man --raw >"$manpage"
[ -s "$manpage" ] || die "cabal man --raw produced an empty manual page"
bin_tmp="$TOOLCHAIN_PREFIX/bin/.cabal.$$"
man_tmp="$TOOLCHAIN_PREFIX/man/man1/.cabal.1.$$"
install -m 755 "$built_cabal" "$bin_tmp"
install -m 644 "$manpage" "$man_tmp"
mv "$bin_tmp" "$TOOLCHAIN_PREFIX/bin/cabal"
bin_tmp=
mv "$man_tmp" "$TOOLCHAIN_PREFIX/man/man1/cabal.1"
man_tmp=
rm -f "$manpage"
manpage=
check_toolchain_tools
rmdir "$lock" || die "Cannot release toolchain lock: $lock"
trap - EXIT HUP INT TERM

cd "$TOOLCHAIN_WORKDIR" || die "Cannot leave prepared source tree"
if [ "$KEEP_BUILD_DIR" -eq 0 ]; then
    case $source_tree in
    "$TOOLCHAIN_WORKDIR"/source/cabal-install) rm -rf "$source_tree" ;;
    *) die "Refusing to remove unexpected source path: $source_tree" ;;
    esac
fi

printf 'Installed cabal-install %s into %s\n' "$CABAL_VERSION" "$TOOLCHAIN_PREFIX"
