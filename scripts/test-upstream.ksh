#!/bin/ksh
# One suite per disposable OpenBSD guest. Only the OpenBSD fixture
# harness runs as root. No signing material is available here.
set -eu
export PATH=/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/bin:/usr/local/sbin
[ "$(uname)" = OpenBSD ] && [ "$(id -u)" = 0 ] && [ "$#" = 4 ] || exit 2
channel=$1 arch=$2 backend=$3 suite=$4
[ "$(machine)" = "$arch" ] || exit 1
case "$channel" in stable) set -- ;; current) set -- -Dsnap -U ;; *) exit 2 ;; esac
case "$backend" in
sqlite) ;;
postgresql) set -- "$@" postgresql-client postgresql-server postgresql-contrib ;;
*) exit 2 ;;
esac
case "$suite" in
openbsd) profile=mq ;;
chat | mq)
    profile=$suite
    set -- "$@" node sqlite3 sqlcipher zstd
    ;;
*) exit 2 ;;
esac
/bin/ksh scripts/toolchain-vm.ksh validate "$channel" "$arch"
pkg_add "$@" dos2unix curl gtar--
home=/home/simplexbuild
su -l simplexbuild -c "cd $home && sh scripts/build-tests.sh $profile $backend $suite"
# No default route, external interfaces, shared database or persistent data.
ifconfig vether99 create rdomain 99
ifconfig lo99 inet 127.0.0.1/8 up
ifconfig lo99 inet6 ::1 prefixlen 128
cd "$home/tree"
if [ "$suite" = openbsd ]; then
    # Run only the reviewed kernel probes in a root-owned fixture tree.
    mkdir -p /root/probes/test/fixtures
    install -m 755 "$home/suite" /root/probes/suite
    install -m 644 haskell-openbsd/test/fixtures/*.c /root/probes/test/fixtures/
    cd /root/probes
    exec route -T99 exec timeout -k 30s 600s ./suite
fi
if [ "$backend" = postgresql ]; then
    install -d -m 700 -o _postgresql /var/test-db
    route -T99 exec su -s /bin/ksh _postgresql -c '
        cd /var/test-db && initdb -D data -U postgres -E UTF8 --auth-host=trust --auth-local=reject &&
        pg_ctl -D data -l postgres.log -o "-h 127.0.0.1 -k /var/test-db" -w start'
fi
# Discover independently, then require exactly the same number of results.
# shellcheck disable=SC2016
route -T99 exec su -s /bin/ksh simplexbuild -c '
    set -eu
    cd /home/simplexbuild/tree/main
    export CI=true PGHOST=127.0.0.1 LC_ALL=en_US.UTF-8 TZ=UTC
    test "$(id -R)" = 99
    mkdir -p tests/tmp
    set -- /home/simplexbuild/suite --no-color --fail-on=empty --jobs=1
    if [ -f simplex-chat.cabal ]; then set -- "$@" --skip="Names page against the store service"; fi
    timeout -k 30s 300s "$@" --dry-run --format=progress
    timeout -k 30s 10800s "$@" --fail-on=pending'
if [ "$backend" = postgresql ]; then
    route -T99 exec su -s /bin/ksh _postgresql -c 'cd /var/test-db && pg_ctl -D data -m fast -w stop'
fi
