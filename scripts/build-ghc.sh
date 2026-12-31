#!/bin/sh
set -eu

# Bootstrap Hadrian with the OpenBSD GHC 9.10.3 package, build GHC 9.14.2 from
# the prepared pinned source tree with the OpenBSD port build flags, and install
# the relocatable binary distribution bin/ and lib/ directory into the private
# toolchain prefix. The prefix must not exist yet; no files are installed
# outside it.

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=scripts/toolchain-common.sh
. "$script_dir/toolchain-common.sh"

toolchain_env
require_openbsd_user
toolchain_target
clean_toolchain_env
for tool in cc python3 gmake gtar autoreconf; do
    require_tool "$tool"
done
check_bootstrap_ghc

source_tree="$TOOLCHAIN_WORKDIR/source/ghc"
check_prepared_info
[ -d "$source_tree" ] ||
    die "Missing prepared GHC source tree; run bootstrap-toolchain.sh first"
build_home="$TOOLCHAIN_WORKDIR/home"
mkdir -p "$build_home" || die "Cannot create isolated build home: $build_home"
HOME=$build_home
export HOME
[ ! -e "$TOOLCHAIN_PREFIX" ] && [ ! -L "$TOOLCHAIN_PREFIX" ] ||
    die "Toolchain prefix already exists: $TOOLCHAIN_PREFIX"
prefix_parent=$(dirname "$TOOLCHAIN_PREFIX")
mkdir -p "$prefix_parent" ||
    die "Cannot create toolchain prefix parent: $prefix_parent"
lock="$TOOLCHAIN_PREFIX.lock"
mkdir "$lock" 2>/dev/null || die "Toolchain prefix is locked: $lock"
stage=
cleanup_stage() {
    [ -z "$stage" ] || rm -rf "$stage"
    rmdir "$lock" 2>/dev/null || true
}
trap cleanup_stage EXIT
trap 'exit 1' HUP INT TERM

# The bootstrap script must consume only the verified tarballs staged by
# prepare-toolchain.pl. Every Hadrian dependency must already be present.
tarballs="$source_tree/_build/tarballs"
verify_bootstrap_tarballs hadrian "$tarballs"

cd "$source_tree"
TMPDIR=$TOOLCHAIN_WORKDIR/tmp
mkdir -p "$TMPDIR"
export TMPDIR
export LC_ALL=en_US.UTF-8

ghc_cc_opts='-Wl,--no-execute-only -Qunused-arguments -Wl,-z,nobtcfi'
CONF_GCC_LINKER_OPTS_STAGE0=$ghc_cc_opts \
    CONF_GCC_LINKER_OPTS_STAGE1=$ghc_cc_opts \
    CONF_GCC_LINKER_OPTS_STAGE2=$ghc_cc_opts \
    CONF_CC_OPTS_STAGE2=$ghc_cc_opts \
    ./configure \
    --prefix="$TOOLCHAIN_PREFIX" \
    --with-ffi-includes=/usr/local/include \
    --with-ffi-libraries=/usr/local/lib \
    --with-gmp-includes=/usr/local/include \
    --with-gmp-libraries=/usr/local/lib \
    --with-iconv-includes=/usr/local/include \
    --with-iconv-libraries=/usr/local/lib \
    --with-system-libffi \
    CC=cc

# Fail instead of downloading if any prepared bootstrap input is missing.
bootstrap_plan="plan-bootstrap-$(printf '%s' "$GHC_BOOTSTRAP_VERSION" | tr '.' '_').json"
[ -f "hadrian/bootstrap/$bootstrap_plan" ] ||
    die "Missing GHC bootstrap plan: hadrian/bootstrap/$bootstrap_plan"
http_proxy=http://127.0.0.1:9 https_proxy=http://127.0.0.1:9 \
    HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 \
    python3 hadrian/bootstrap/bootstrap.py --no-archive \
    -w "$(command -v ghc)" \
    -d "hadrian/bootstrap/$bootstrap_plan"

verify_bootstrap_tarballs hadrian "$tarballs"

env -i \
    PATH="$PATH" \
    HOME="$HOME" \
    TMPDIR="$TMPDIR" \
    LC_ALL=en_US.UTF-8 \
    TZ=UTC \
    AUTOCONF_VERSION=2.71 \
    AUTOMAKE_VERSION=1.16 \
    _build/bin/hadrian \
    '*.*.ghc.link.opts+=-optl-Wl,--no-execute-only' \
    '*.*.ghc.link.opts+=-optl-Qunused-arguments' \
    '*.*.ghc.link.opts+=-L/usr/local/lib' \
    '*.rts.ghc.c.opts+=-optc-fno-ret-protector' \
    --docs=none \
    --flavour=release \
    --no-color \
    --jobs="$GHC_BUILD_JOBS" \
    binary-dist-dir

set -- "$source_tree"/_build/bindist/ghc-"$GHC_VERSION"-*
[ "$#" -eq 1 ] && [ -d "$1" ] ||
    die "Expected one GHC binary distribution directory, found: $*"
bindist=$1
[ -x "$bindist/bin/ghc" ] ||
    die "Missing GHC compiler in binary distribution: $bindist"
[ -d "$bindist/lib" ] ||
    die "Missing GHC library directory in binary distribution: $bindist"

stage="$TOOLCHAIN_PREFIX.stage.$$"
mkdir "$stage"
cp -RPp "$bindist/bin" "$bindist/lib" "$stage/"
if [ ! -e "$stage/bin/ghci" ] && [ ! -L "$stage/bin/ghci" ]; then
    cat >"$stage/bin/ghci" <<'EOF'
#!/bin/sh
exec "$(dirname -- "$0")/ghc" --interactive "$@"
EOF
    chmod 755 "$stage/bin/ghci"
fi
for extra in share docs man; do
    if [ -d "$bindist/$extra" ]; then
        cp -RPp "$bindist/$extra" "$stage/"
    fi
done
mkdir -p "$stage/share/simplex-toolchain"
[ ! -e "$TOOLCHAIN_PREFIX" ] && [ ! -L "$TOOLCHAIN_PREFIX" ] ||
    die "Toolchain prefix appeared while building: $TOOLCHAIN_PREFIX"
mv "$stage" "$TOOLCHAIN_PREFIX"
stage=
rmdir "$lock" || die "Cannot release toolchain lock: $lock"
trap - EXIT HUP INT TERM

installed_version=$("$TOOLCHAIN_PREFIX/bin/ghc" --numeric-version)
[ "$installed_version" = "$GHC_VERSION" ] ||
    die "Installed GHC $GHC_VERSION expected, found $installed_version"

cd "$TOOLCHAIN_WORKDIR" || die "Cannot leave prepared source tree"
if [ "$KEEP_BUILD_DIR" -eq 0 ]; then
    case $source_tree in
    "$TOOLCHAIN_WORKDIR"/source/ghc) rm -rf "$source_tree" ;;
    *) die "Refusing to remove unexpected source path: $source_tree" ;;
    esac
fi

printf 'Installed GHC %s into %s\n' "$GHC_VERSION" "$TOOLCHAIN_PREFIX"
