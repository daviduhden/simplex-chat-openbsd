#!/bin/ksh
set -eu

# Toolchain stage for a disposable OpenBSD guest. Runs as root, installs the
# official packages needed to bootstrap/build or validate the private toolchain,
# copies the repository inputs and any toolchain archive into the unprivileged
# simplexbuild account, and then performs the work there.
#
#   toolchain-vm.ksh build stable|current amd64|arm64
#   toolchain-vm.ksh validate stable|current amd64|arm64

[ "$#" -eq 3 ] || exit 2
stage=$1
channel=$2
arch=$3
case "$stage" in build | validate) ;; *) exit 2 ;; esac
case "$channel" in stable | current) ;; *) exit 2 ;; esac
case "$arch" in amd64 | arm64) ;; *) exit 2 ;; esac
/bin/ksh scripts/check-vm.ksh "$channel"
[ "$(machine)" = "$arch" ] || {
    print -u2 -- "Guest architecture does not match $arch"
    exit 1
}

build_home=/home/simplexbuild

set --
if [ "$channel" = current ]; then set -- -Dsnap; fi
if [ "$stage" = build ]; then
    # Python, GNU make/tar, autoconf/automake, and the OpenBSD GHC 9.10.3
    # bootstrap package are build-time dependencies; the final GHC and
    # cabal-install are installed only into the private prefix.
    set -- "$@" ghc%9.10 python%3.14 gmake gtar autoconf%2.71 automake%1.16 metaauto gmp libffi \
        libiconv dos2unix xz bash
else
    # Validation only needs the runtime libraries used by the built compiler
    # and the base-system C compiler for the smoke test.
    set -- "$@" gmp libffi libiconv
fi
pkg_add "$@"

id simplexbuild >/dev/null 2>&1 ||
    useradd -m -s /bin/ksh -L pbuild simplexbuild
cp -R scripts sources patches man rc.d docs README.md AGENTS.md "$build_home/"

if [ "$stage" = build ]; then
    chown -R simplexbuild "$build_home"
    su -l simplexbuild -c "cd '$build_home' && env TOOLCHAIN_CHANNEL='$channel' TOOLCHAIN_ARCH='$arch' TOOLCHAIN_PREFIX='$build_home/toolchain' TOOLCHAIN_WORKDIR='$build_home/toolchain-work' TOOLCHAIN_CACHE='$build_home/toolchain-cache' TOOLCHAIN_OUTPUT='$build_home/out' GHC_BUILD_JOBS='2' CABAL_BUILD_JOBS='2' sh -c 'sh scripts/build-toolchain.sh && sh scripts/validate-toolchain.sh && sh scripts/package-toolchain.sh'"
    mkdir -p out
    cp "$build_home"/out/toolchain-openbsd-* out/
else
    [ -d toolchain ] || {
        print -u2 -- "Missing toolchain artifact directory"
        exit 1
    }
    mkdir -p "$build_home/artifact"
    cp -R toolchain/. "$build_home/artifact/"
    chown -R simplexbuild "$build_home"
    su -l simplexbuild -c "cd '$build_home/artifact' && set -- *.sha256 && [ \"\$#\" -eq 1 ] && sha256 -C \"\$1\" && mkdir -p '$build_home/validated-toolchain' && tar -xzf toolchain-*.tar.gz -C '$build_home/validated-toolchain' && cd '$build_home' && env TOOLCHAIN_CHANNEL='$channel' TOOLCHAIN_ARCH='$arch' TOOLCHAIN_PREFIX='$build_home/validated-toolchain' TOOLCHAIN_WORKDIR='$build_home/validate-work' TOOLCHAIN_CACHE='$build_home/toolchain-cache' sh scripts/validate-toolchain.sh"
fi
