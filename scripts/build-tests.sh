#!/bin/sh
# Build test components outside the distribution projects and package cache.
set -eu
[ "$(uname)" = OpenBSD ] && [ "$(id -u)" != 0 ] || exit 2
profile=$1 backend=$2 suite=$3
root=$PWD
export TOOLCHAIN_PREFIX="$root/validated-toolchain"
export PATH="$TOOLCHAIN_PREFIX/bin:/usr/local/bin:/usr/bin:/bin"
export CABAL_DIR="$root/test-cabal" LC_ALL=en_US.UTF-8
unset CABAL_CONFIG GHC_ENVIRONMENT GHC_PACKAGE_PATH GHC_TOP_DIR
mkdir "$CABAL_DIR"
printf 'repository hackage.haskell.org\n  url: https://hackage.haskell.org/\nhttp-transport: curl\n' >"$CABAL_DIR/config"
perl scripts/prepare-sources.pl "$profile" tree downloads "$backend"
cd tree/main
case "$suite" in
chat)
    package=simplex-chat
    # Chat tests run in-process SMP and XFTP servers.
    sed -i 's/+client_library/-client_library/' cabal.project.local
    ;;
mq)
    package=simplexmq
    sed -i 's/-client_library/-client_library +slow_servers/' cabal.project.local
    ;;
openbsd)
    package=openbsd
    index_state=$(sed -n 's/^index-state:[[:space:]]*//p' "$root/sources/common.project")
    [ -n "$index_state" ] || { echo "Missing index-state in sources/common.project" >&2; exit 1; }
    cd ../haskell-openbsd
    printf 'packages: .\nindex-state: %s\npackage openbsd\n  flags: +openbsd80\n' "$index_state" >cabal.project
    ;;
*) exit 2 ;;
esac
if [ "$backend" = postgresql ]; then export PKG_CONFIG_PATH=/usr/local/lib/pkgconfig; fi
printf '\npackage %s\n  tests: True\n' "$package" >>cabal.project.local
target="$package:test:$package-test"
if [ "$suite" = openbsd ]; then target=openbsd:test:openbsd-tests; fi
cabal="$TOOLCHAIN_PREFIX/bin/cabal"
"$cabal" update
"$cabal" v2-build -j1 "$target"
binary=$("$cabal" list-bin "$target")
install -m 755 "$binary" "$root/suite"
if [ "$suite" = chat ]; then sh "$root/scripts/test-chat-web.sh" "$PWD"; fi
if [ "$suite" = mq ]; then
    cd xftp-web
    cp "$root/sources/xftp-web.lock.json" package-lock.json
    npm ci --ignore-scripts --no-audit --no-fund
    ln -sf ../../../libsodium-sumo/dist/modules-sumo-esm/libsodium-sumo.mjs node_modules/libsodium-wrappers-sumo/dist/modules-sumo-esm/libsodium-sumo.mjs
    npm run build
fi
