#!/bin/ksh
set -eu

# Toolchain stage for a disposable OpenBSD guest. Runs as root, installs the
# official packages needed to bootstrap/build or validate the private toolchain,
# copies the repository inputs (including README.md, AGENTS.md, SKILLS.md,
# agents/, and LICENSE) and any toolchain archive into the unprivileged
# simplexbuild account, and
# then performs the work there.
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

# Reject missing inputs or symlinks in files copied from the checkout before
# handing them to the builder account.
input_paths="scripts sources patches tests man rc.d docs agents README.md AGENTS.md SKILLS.md LICENSE"
for path in $input_paths; do
    [ -e "$path" ] || [ -L "$path" ] || {
        print -u2 -- "Missing repository input: $path"
        exit 1
    }
    [ ! -L "$path" ] || {
        print -u2 -- "Refusing symlinked input: $path"
        exit 1
    }
done
if find scripts sources patches tests man rc.d docs agents -type l -print | grep -q .; then
    print -u2 -- "Refusing symlinks inside input directories"
    exit 1
fi

set --
if [ "$channel" = current ]; then set -- -Dsnap -U; fi
if [ "$stage" = build ]; then
    # Python, GNU make/tar, autoconf/automake, and the OpenBSD GHC 9.10.3
    # bootstrap package are build-time dependencies; the final GHC and
    # cabal-install are installed only into the private prefix.
    set -- "$@" ghc python%3 gmake gtar-- autoconf%2.71 automake%1.16 metaauto gmp libffi \
        libiconv dos2unix xz bash
else
    # Validation only needs the runtime libraries used by the built compiler
    # and the base-system C compiler for the smoke test.
    set -- "$@" gmp libffi libiconv
fi
/bin/ksh scripts/pkg-add-retry.sh "$@"

id simplexbuild >/dev/null 2>&1 ||
    useradd -m -s /bin/ksh -L pbuild simplexbuild
rm -rf "$build_home/artifact" "$build_home/out" "$build_home/toolchain" \
    "$build_home/toolchain-work" "$build_home/validated-toolchain" \
    "$build_home/validate-work"
for path in $input_paths; do
    rm -rf "${build_home:?}/$path"
done
cp -RPp scripts sources patches tests man rc.d docs agents README.md AGENTS.md SKILLS.md LICENSE "$build_home/"

if [ "$stage" = build ]; then
    chown -R simplexbuild "$build_home"
    su -l simplexbuild -c "cd '$build_home' && env TOOLCHAIN_CHANNEL='$channel' TOOLCHAIN_ARCH='$arch' TOOLCHAIN_PREFIX='$build_home/toolchain' TOOLCHAIN_WORKDIR='$build_home/toolchain-work' TOOLCHAIN_CACHE='$build_home/toolchain-cache' TOOLCHAIN_OUTPUT='$build_home/out' GHC_BUILD_JOBS='2' CABAL_BUILD_JOBS='2' sh -c 'sh scripts/build-toolchain.sh && sh scripts/validate-toolchain.sh && sh scripts/package-toolchain.sh'"
    rm -rf out
    mkdir out
    rm -f out/toolchain-openbsd-*
    set -- "$build_home"/out/toolchain-openbsd-*.tar.gz
    [ "$#" -eq 1 ] && [ -f "$1" ] || {
        print -u2 -- "Expected exactly one packaged toolchain archive"
        exit 1
    }
    cp "$1" "$1.sha256" out/
else
    [ -d toolchain ] || {
        print -u2 -- "Missing toolchain artifact directory"
        exit 1
    }
    mkdir -p "$build_home/artifact"
    cp -RPp toolchain/. "$build_home/artifact/"
    chown -R simplexbuild "$build_home"
    su -l simplexbuild -c "cd '$build_home' && env TOOLCHAIN_CHANNEL='$channel' TOOLCHAIN_ARCH='$arch' TOOLCHAIN_PREFIX='$build_home/validated-toolchain' TOOLCHAIN_WORKDIR='$build_home/validate-work' TOOLCHAIN_CACHE='$build_home/toolchain-cache' ARTIFACT_DIR='$build_home/artifact' RESTORE_PREFIX='$build_home/validated-toolchain' sh -c 'sh scripts/restore-toolchain.sh \"\$ARTIFACT_DIR\" \"\$RESTORE_PREFIX\" && sh scripts/validate-toolchain.sh'"
fi
