#!/bin/ksh
set -eu

# Build stage for the disposable OpenBSD guest started by the manual workflow.
#
# Runs as root in the guest after upgrade/check verified the selected channel.
# Installs official packages for the requested backend, copies the repository
# inputs listed below (scripts, sources, patches, man, rc.d, docs, README,
# AGENTS) into the unprivileged simplexbuild account, runs scripts/build.pl
# there, and flattens the resulting variant files into out/ for upload-artifact.
# The guest is disposable, so accounts and packages are recreated on each run.
[ "$#" -eq 1 ] || [ "$#" -eq 2 ] || exit 2
channel=$1
backend=${2:-sqlite}
case "$channel" in stable | current) ;; *) exit 2 ;; esac
case "$backend" in sqlite | postgresql | all) ;; *) exit 2 ;; esac
/bin/ksh scripts/check-vm.ksh "$channel"

# Build the pkg_add argv in "$@": -Dsnap selects the snapshot repository on
# -current, sqlcipher is needed by both backends (the server PostgreSQL build
# still compiles upstream SQLCipher agent modules), and postgresql-client supplies
# libpq.pc for PostgreSQL variants.
set --
if [ "$channel" = current ]; then set -- -Dsnap; fi
set -- "$@" ghc cabal-install gmp libffi libiconv sqlcipher zstd dos2unix
case "$backend" in
sqlite) ;;
postgresql | all) set -- "$@" postgresql-client ;;
esac
pkg_add "$@"
# OpenBSD's default login class caps datasize at 1536 MiB, which GHC exceeds
# when compiling large Chat modules; use the base pbuild class (16 GiB limit).
useradd -m -s /bin/ksh -L pbuild simplexbuild
build_home=/home/simplexbuild
cp -R scripts sources patches man rc.d docs README.md AGENTS.md "$build_home/"
chown -R simplexbuild "$build_home"
# Keep the working tree and build outputs owned by the unprivileged builder.
# Build one module at a time so large Chat modules stay within guest RAM.
su -l simplexbuild -c "BUILD_JOBS=1 perl scripts/build.pl $channel out $backend"
# Flatten each variant directory so upload-artifact receives the three assets
# directly in out/, matching publish.pl's per-artifact layout.
mkdir out
cp "$build_home"/out/simplex-*/* out/
