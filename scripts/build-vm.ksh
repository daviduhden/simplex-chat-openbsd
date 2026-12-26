#!/bin/ksh
set -eu

# Build stage for the disposable OpenBSD guest started by the manual workflow.
#
# Runs as root in the guest after upgrade/check verified the selected channel.
# Installs official packages for the requested backend, restores the packaged
# private GHC 9.14.2 and cabal-install 3.16.1.0 toolchain produced by the
# workflow's toolchain job into the unprivileged simplexbuild account, copies
# the repository inputs listed below (scripts, sources, patches, tests, man, rc.d,
# docs, README, AGENTS) into that account, validates the toolchain, runs
# scripts/build.pl there, and flattens the resulting variant files into out/
# for upload-artifact. No OpenBSD ghc or cabal-install package is installed.
# The guest is disposable, so accounts and packages are recreated on each run.
# The copied repository inputs include README.md, AGENTS.md, and LICENSE.
[ "$#" -eq 1 ] || [ "$#" -eq 2 ] || exit 2
channel=$1
backend=${2:-sqlite}
case "$channel" in stable | current) ;; *) exit 2 ;; esac
case "$backend" in sqlite | postgresql | all) ;; *) exit 2 ;; esac
/bin/ksh scripts/check-vm.ksh "$channel"
[ "$(machine)" = amd64 ] || {
    print -u2 -- "Hosted build guest architecture must be amd64"
    exit 1
}

# Build the pkg_add argv in "$@": -Dsnap selects the snapshot repository on
# -current, sqlcipher is needed by both backends (the server PostgreSQL build
# still compiles upstream SQLCipher agent modules), postgresql-client supplies
# libpq.pc for PostgreSQL variants, and curl supplies Cabal's HTTPS transport
# for Hackage metadata and package tarballs. GHC and cabal-install are not
# installed from packages; the workflow-built toolchain archive supplies them
# in a private prefix.
build_home=/home/simplexbuild
input_paths="scripts sources patches tests man rc.d docs README.md AGENTS.md SKILLS.md LICENSE"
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
if find scripts sources patches tests man rc.d docs -type l -print | grep -q .; then
    print -u2 -- "Refusing symlinks inside input directories"
    exit 1
fi
set --
if [ "$channel" = current ]; then set -- -Dsnap -U; fi
set -- "$@" gmp libffi libiconv sqlcipher zstd dos2unix curl gtar--
case "$backend" in
sqlite) ;;
postgresql | all) set -- "$@" postgresql-client postgresql-server postgresql-contrib ;;
esac
pkg_add "$@"
# OpenBSD's default login class caps datasize at 1536 MiB, which GHC exceeds
# when compiling large Chat modules; use the base pbuild class (16 GiB limit).
id simplexbuild >/dev/null 2>&1 ||
    useradd -m -s /bin/ksh -L pbuild simplexbuild
rm -rf "$build_home/artifact" "$build_home/out" "$build_home/toolchain" \
    "$build_home/validate-work"
for path in $input_paths; do
    rm -rf "${build_home:?}/$path"
done
cp -RPp scripts sources patches tests man rc.d docs README.md AGENTS.md SKILLS.md LICENSE "$build_home/"
[ -d toolchain ] || {
    print -u2 -- "Missing packaged toolchain artifact directory"
    exit 1
}
mkdir -p "$build_home/artifact"
cp -RPp toolchain/. "$build_home/artifact/"
chown -R simplexbuild "$build_home"
# Verify the archive checksum, restore the relocatable prefix under the
# unprivileged account, validate the compiler and package manager, then build
# SimpleX using only that private toolchain. BUILD_JOBS=1 keeps large Chat
# modules within guest RAM.
su -l simplexbuild -c "cd '$build_home' && env TOOLCHAIN_PREFIX='$build_home/toolchain' TOOLCHAIN_WORKDIR='$build_home/validate-work' TOOLCHAIN_CACHE='$build_home/toolchain-cache' ARTIFACT_DIR='$build_home/artifact' RESTORE_PREFIX='$build_home/toolchain' sh -c 'sh scripts/restore-toolchain.sh \"\$ARTIFACT_DIR\" \"\$RESTORE_PREFIX\" && sh scripts/validate-toolchain.sh' && env TOOLCHAIN_PREFIX='$build_home/toolchain' DIST_COMMIT='$DIST_COMMIT' DIST_RUN='$DIST_RUN' BUILD_JOBS=1 perl scripts/build.pl $channel out $backend"
# For a single backend flatten the variant directory so upload-artifact receives
# the three assets directly in out/, matching publish.pl's per-artifact layout.
# For the local "all" mode preserve one subdirectory per variant.
rm -rf out
mkdir out
if [ "$backend" = all ]; then
    for dir in "$build_home"/out/simplex-*; do
        [ -d "$dir" ] || exit 1
        name=$(basename "$dir")
        mkdir -p "out/$name"
        cp "$dir"/* "out/$name/"
    done
else
    set -- "$build_home"/out/simplex-*
    [ "$#" -eq 1 ] && [ -d "$1" ] || {
        print -u2 -- "Expected exactly one SimpleX variant directory"
        exit 1
    }
    su -l simplexbuild -c "cd '$build_home' && sh scripts/package-openbsd.sh out/simplex-* packages"
    cp "$1"/* out/
    cp "$build_home"/packages/*.tgz* out/
    set -- "$PWD"/out/*.tgz
    [ "$#" -eq 1 ] || exit 1
    sh scripts/test-packages.sh "$1"
fi
