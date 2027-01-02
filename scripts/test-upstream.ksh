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
# Raise the builder class above the base 512 open-file limit; the MQ
# proxy stress test and Chat PostgreSQL fixture open more sockets.
# Leave the fragment as text so tc=default resolves from /etc/login.conf.
install -d /etc/login.conf.d
cat > /etc/login.conf.d/pbuild <<'EOF'
pbuild:\
    :datasize-max=infinity:\
    :datasize-cur=16G:\
    :maxproc-max=1024:\
    :maxproc-cur=1024:\
    :openfiles-max=4096:\
    :openfiles-cur=4096:\
    :stacksize-cur=8M:\
    :priority=5:\
    :tc=default:
EOF
/bin/ksh scripts/toolchain-vm.ksh validate "$channel" "$arch"
/bin/ksh scripts/pkg-add-retry.sh "$@" dos2unix curl gtar--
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
# The MQ proxy stress test opens 500 concurrent sessions; OpenBSD clamps
# listen(2) backlogs to kern.somaxconn, which defaults to 128.
sysctl kern.somaxconn=1024 >/dev/null
[ "$(sysctl -n kern.somaxconn)" = 1024 ] || {
    printf 'kern.somaxconn is not 1024\n' >&2
    exit 1
}
if [ "$backend" = postgresql ]; then
    install -d -m 700 -o _postgresql /var/test-db
    # Keep a small swap file on the disposable guest when the image has room:
    # the PostgreSQL suites create and drop thousands of databases and a stalled
    # page daemon otherwise starves sshd during long runs.
    if [ ! -e /var/swap ]; then
        avail_kb=$(df -k /var | awk 'NR == 2 { print $4 }')
        swap_mb=0
        if [ "${avail_kb:-0}" -ge 3145728 ]; then
            swap_mb=1024
        elif [ "${avail_kb:-0}" -ge 2097152 ]; then
            swap_mb=512
        fi
        if [ "$swap_mb" -gt 0 ]; then
            if ! (umask 077 && dd if=/dev/zero of=/var/swap bs=1048576 count="$swap_mb" >/dev/null 2>&1); then
                rm -f /var/swap
                printf '%s\n' 'Could not create PostgreSQL test swap' >&2
            elif ! swapctl -a /var/swap >/dev/null 2>&1; then
                rm -f /var/swap
                printf '%s\n' 'Could not enable PostgreSQL test swap' >&2
            fi
        else
            printf 'Skipping PostgreSQL test swap: only %s KB free\n' "${avail_kb:-0}" >&2
        fi
    fi
    max_connections=500
    if [ "$suite" = chat ]; then max_connections=3000; fi
    # Keep the fragment uncompiled so tc=daemon resolves from /etc/login.conf.
    cat > /etc/login.conf.d/postgresql <<'EOF'
postgresql:\
    :datasize=8192M:\
    :maxproc-cur=4096:\
    :maxproc-max=4096:\
    :openfiles-cur=4096:\
    :openfiles-max=4096:\
    :tc=daemon:
EOF
    usermod -L postgresql _postgresql
    sysctl kern.seminfo.semmni=512 kern.seminfo.semmns=8192 >/dev/null
    sysctl kern.maxproc=4096 kern.maxthread=8192 kern.maxfiles=32768 >/dev/null
    pg_openfiles=$(route -T99 exec su -s /bin/ksh _postgresql -c 'ulimit -n')
    [ "$pg_openfiles" = 4096 ] || {
        printf 'PostgreSQL openfiles limit is %s, expected 4096\n' "$pg_openfiles" >&2
        exit 1
    }
    if ! route -T99 exec su -s /bin/ksh _postgresql -c "
        cd /var/test-db && initdb -D data -U postgres -E UTF8 --auth-host=trust --auth-local=reject &&
        pg_ctl -D data -l postgres.log -o '-h 127.0.0.1 -k /var/test-db -c max_connections=$max_connections -c fsync=off -c synchronous_commit=off -c full_page_writes=off -c wal_level=minimal -c max_wal_senders=0 -c archive_mode=off -c autovacuum=off -c checkpoint_timeout=30min -c checkpoint_completion_target=0.9 -c max_wal_size=1GB -c min_wal_size=256MB -c work_mem=4MB -c maintenance_work_mem=64MB' -w start"; then
        printf '%s\n' 'PostgreSQL test cluster failed to start; log tail:' >&2
        tail -200 /var/test-db/postgres.log >&2 || true
        exit 1
    fi
fi
diagnostics_pid=
trap 'if [ -n "$diagnostics_pid" ]; then kill "$diagnostics_pid" 2>/dev/null || true; wait "$diagnostics_pid" 2>/dev/null || true; fi' EXIT
trap 'exit 1' HUP INT TERM
(
    set +e
    while sleep 120; do
        printf '[guest diag %s]\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
        df -k /var / | tail -2
        if [ "$backend" = postgresql ]; then
            swapctl -s 2>/dev/null || true
        fi
        ps axww -o pid,stat,%cpu,%mem,rss,command | sort -k5 -nr | head -6
        if [ "$backend" = postgresql ]; then
            tail -n 2 /var/test-db/postgres.log 2>/dev/null || true
        fi
    done
) &
diagnostics_pid=$!
# Discover independently, then require exactly the same number of results.
test_status=0
# shellcheck disable=SC2016
route -T99 exec su -s /bin/ksh simplexbuild -c '
    set -eu
    cd /home/simplexbuild/tree/main
    export CI=true PGHOST=127.0.0.1 LC_ALL=en_US.UTF-8 TZ=UTC
    test "$(id -R)" = 99
    [ "$(ulimit -n)" = 4096 ] || { echo "builder openfiles is $(ulimit -n), expected 4096" >&2; exit 1; }
    mkdir -p tests/tmp
    set -- /home/simplexbuild/suite --no-color --fail-on=empty --jobs=1
    if [ -f simplex-chat.cabal ]; then set -- "$@" --skip="Names page against the store service"; fi
    timeout -k 30s 300s "$@" --dry-run --format=progress
    timeout -k 30s 14400s "$@" --fail-on=pending' || test_status=$?
if [ "$backend" = postgresql ]; then
    if [ "$test_status" -ne 0 ]; then
        printf '%s\n' 'PostgreSQL test cluster diagnostics:' >&2
        route -T99 exec su -s /bin/ksh _postgresql -c '
            cd /var/test-db
            ulimit -a
            psql -h 127.0.0.1 -U postgres -d postgres -Atc "SHOW max_connections"
        ' >&2 || true
        printf '%s\n' 'Guest diagnostics:' >&2
        df -k /var / >&2 || true
        swapctl -s >&2 || true
        dmesg | tail -100 >&2 || true
    fi
    route -T99 exec su -s /bin/ksh _postgresql -c 'cd /var/test-db && pg_ctl -D data -m fast -w stop' || true
    if [ "$test_status" -ne 0 ]; then
        printf '%s\n' 'PostgreSQL test cluster log tail:' >&2
        tail -200 /var/test-db/postgres.log >&2 || true
    fi
fi
exit "$test_status"
