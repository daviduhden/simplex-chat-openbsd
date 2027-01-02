#!/bin/ksh
set -eu

# Run in the disposable build guest. Use the same unprivileged account
# and verify the checksum manifest again before staging the package.
[ "$(uname -s)" = OpenBSD ] && [ "$(id -u)" = 0 ] || exit 1
home=/home/simplexbuild
set -- "$PWD"/out/*-"$(machine)"-*.sha256
[ "$#" -eq 1 ] && [ -f "$1" ] && [ ! -L "$1" ] || exit 1
variant=$(basename "$1" .sha256)
case "$variant" in
simplex-*-"$(machine)"-sqlite | simplex-*-"$(machine)"-postgresql) ;;
*) exit 1 ;;
esac
mkdir "$home/package-input"
mkdir "$home/package-input/$variant"
cp "$1" "out/$variant.tar.gz" "out/$variant-source.tar.gz" "$home/package-input/$variant/"
chown -R simplexbuild "$home/package-input"
su -l simplexbuild -c "cd $home && timeout -k 10s 600s sh -x scripts/package-openbsd.sh package-input/simplex-* packages"
perl -Iscripts -MGuestExport -e 'GuestExport::run(@ARGV)' \
    package "$(uname -r)" "$(machine)" "$variant"
