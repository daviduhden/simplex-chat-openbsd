#!/bin/sh
# Destructive lifecycle checks only for a fresh, disposable workflow VM.
set -eu
umask 077
export PATH=/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/bin:/usr/local/sbin
diagnostic=0
if [ "${1:-}" = --diagnostic ]; then
    diagnostic=1
    shift
fi
[ "$(uname -s)" = OpenBSD ] && [ "$(id -u)" = 0 ] && [ "$#" = 1 ] || exit 2
case "$1" in
/*/simplex-openbsd-*-sqlite.tgz) backend=sqlite ;;
/*/simplex-openbsd-*-postgresql.tgz) backend=postgresql ;;
*) exit 2 ;;
esac
pkg=$(basename "$1" .tgz)
version=${pkg#simplex-openbsd-}
version=${version%%-*}
printf '%s\n' "$version" | grep -Eq '^[0-9]{8}(p[1-9][0-9]*)?$'
for path in /etc/simplex /var/simplex /home/simplextest; do
    [ ! -e "$path" ] && [ ! -L "$path" ] || exit 1
done
for account in _simplexsmp _simplexxftp simplextest; do
    if id "$account" >/dev/null 2>&1; then exit 1; fi
done
if pkg_info -qe 'simplex-openbsd-*'; then exit 1; fi
(
    cd "$(dirname "$1")"
    sha256 -C "$pkg.tgz.sha256" "$pkg.tgz"
)
# Check version comparisons with the native package parser.
pkg_info -qr 'simplex-openbsd->7.2.0.0' "$pkg"
day=${version%p*}
# pkg_info version constraints without an explicit p number ignore
# patch levels. Compare concrete names with the package tools' parser.
perl -MOpenBSD::PackageName -e '
    my ($pkg, $day) = @ARGV;
    my ($version, $flavor) = $pkg =~ /^simplex-openbsd-([0-9p]+)-(.+)$/ or die;
    sub older {
        my ($a, $b) = map {
            OpenBSD::PackageName->from_string("simplex-openbsd-$_-$flavor")
        } @_;
        die "Bad package order: @_\n" unless $a->compare($b) < 0;
    }
    older("7.2.0.0", $version);
    older($day, "${day}p1");
    older("${day}p1", "${day}p2");
    if ($version =~ /p([0-9]+)$/) {
        older($1 > 1 ? $day . "p" . ($1 - 1) : $day, $version);
    }
' "$pkg" "$day"
unset TRUSTED_PKG_PATH
if [ "$diagnostic" = 1 ]; then
    # Compiler diagnostics never reach the signer or publication.
    PKG_PATH="$(dirname "$1")" pkg_add -I -D unsigned "$1"
else
    key=docs/simplex-openbsd-pkg.pub
    signify -Vz -p "$key" -x "$1" >/dev/null
    (
        case "$pkg" in
        *-current-amd64-*) set -- -Dsnap -U ;;
        *-stable-amd64-*) set -- ;;
        *) exit 2 ;;
        esac
        set -- "$@" gmp libffi libiconv sqlcipher zstd
        if [ "$backend" = postgresql ]; then
            set -- "$@" postgresql-client postgresql-server postgresql-contrib
        fi
        pkg_add "$@"
    )
    useradd -m -s /bin/ksh -L pbuild simplexbuild
    install -o root -g wheel -m 644 "$key" /etc/signify/
    PKG_PATH="$(dirname "$1")" pkg_add -I "$1"
fi
pkg_info -e "$pkg"
pkg_info -L "$pkg"
for program in simplex-chat smp-server xftp-server; do
    bin="/usr/local/bin/$program"
    [ "$(stat -f '%Su:%Lp' "$bin")" = root:755 ]
    [ -s "/usr/local/man/man1/$program.1" ]
    su -s /bin/ksh simplexbuild -c "$bin --version && $bin --help >/dev/null"
    ldd "$bin"
done
# Assign a fresh routing domain with only a loopback address. Even a
# listener bound to all interfaces stays inside the test network.
if ifconfig lo99 >/dev/null 2>&1; then exit 1; fi
private=$(mktemp -d /tmp/simplex-lifecycle.XXXXXXXX)
network=0
cluster=0
services=
pg=/var/simplex/pg
cleanup() {
    result=$?
    trap - EXIT HUP INT TERM
    set +e
    if [ "$result" -ne 0 ]; then
        # Never print raw logs, command lines, addresses, or credentials.
        if [ -f "$private/xftp.log" ]; then
            awk '
                /ERROR|ERR |failed|exception/ { errors++ }
                /WARN/ { warnings++ }
                /file worker|IPC/ { ipc++ }
                /Permission denied|Operation not permitted/ { denied++ }
                END {
                    printf "XFTP diagnostics: errors=%d warnings=%d IPC=%d denied=%d\n",
                        errors, warnings, ipc, denied
                }' "$private/xftp.log" >&2
            ps -axww -o pid=,stat=,pledge=,rtable=,comm= |
                awk '$4 == 99 && $NF == "xftp-server"' >&2
        fi
        for service in $services; do
            timeout -k 2s 10s rcctl stop "$service" >/dev/null 2>&1
            rcctl disable "$service" >/dev/null 2>&1
        done
        if [ "$network" = 1 ]; then
            # Only these test accounts were created in this routing domain.
            for signal in TERM KILL; do
                for user in simplextest _simplexxftp _simplexsmp; do
                    id "$user" >/dev/null 2>&1 || continue
                    pkill -"$signal" -T 99 -u "$user" '.*' 2>/dev/null
                done
                if [ "$signal" = TERM ]; then sleep 1; fi
            done
        fi
        if [ "$cluster" = 1 ]; then
            su -s /bin/ksh _postgresql -c "cd $pg && /usr/local/bin/pg_ctl -D data -m fast -t 10 -w stop"
        fi
        if [ "$network" = 1 ]; then
            ifconfig vether99 destroy
            ifconfig lo99 destroy
        fi
    fi
    rm -rf "$private"
    exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
ifconfig vether99 create rdomain 99
network=1
ifconfig lo99 inet 127.0.0.1/8 up
install -d -m 755 /etc/simplex /var/simplex
for relay in smp xftp; do
    user="_simplex$relay"
    [ "$(stat -f '%Su:%Lp' "/etc/rc.d/${relay}_server")" = root:755 ]
    groupadd "$user"
    useradd -g "$user" -d /var/empty -s /sbin/nologin "$user"
    install -d -m 700 -o "$user" -g "$user" \
        "/etc/simplex/$relay-server" "/var/simplex/$relay-server"
done
install -d -m 700 -o _simplexxftp -g _simplexxftp /var/simplex/xftp-files
useradd -m -s /bin/ksh simplextest
install -m 644 scripts/test-chat.pl /home/simplextest/test-chat.pl
cd /
smp=/etc/simplex/smp-server
xftp=/etc/simplex/xftp-server
su -s /bin/ksh _simplexsmp -c 'umask 077; /usr/local/bin/smp-server init --yes --no-password --disable-web -n 127.0.0.1' >/dev/null
su -s /bin/ksh _simplexxftp -c 'umask 077; /usr/local/bin/xftp-server init -n 127.0.0.1 --path /var/simplex/xftp-files --quota 100mb' >/dev/null
smp_ini=$smp/smp-server.ini
xftp_ini=$xftp/file-server.ini
sed -i 's/^port = .*/port = 5223/' "$smp_ini"
sed -i 's/^port = .*/port = 8443/' "$xftp_ini"
if [ "$backend" = postgresql ]; then
    # A new socket-only cluster with peer authentication for local users.
    install -d -m 755 -o _postgresql -g _postgresql "$pg"
    su -s /bin/ksh _postgresql -c "cd $pg && /usr/local/bin/initdb -D data -U _postgresql --auth-local=peer --auth-host=reject -E UTF8"
    printf "%s\n" "listen_addresses = ''" "unix_socket_directories = '$pg'" >>"$pg/data/postgresql.conf"
    cluster=1
    su -s /bin/ksh _postgresql -c "cd $pg && /usr/local/bin/pg_ctl -D data -l postgres.log -w start"
    su -s /bin/ksh _postgresql -c "/usr/local/bin/psql -X -v ON_ERROR_STOP=1 -h $pg -d postgres" <<'SQL'
CREATE ROLE _simplexsmp LOGIN;
CREATE DATABASE smp OWNER _simplexsmp;
\connect smp
CREATE EXTENSION pgcrypto;
CREATE SCHEMA smp_server AUTHORIZATION _simplexsmp;
CREATE ROLE _simplexxftp LOGIN;
CREATE DATABASE xftp OWNER _simplexxftp;
\connect xftp
CREATE SCHEMA xftp_server AUTHORIZATION _simplexxftp;
CREATE ROLE simplextest LOGIN;
CREATE DATABASE chat OWNER simplextest;
\connect chat
CREATE EXTENSION pgcrypto;
SQL
    sed -i -e 's/^store_queues = memory/store_queues = database/' \
        -e 's/^store_messages = memory/store_messages = database/' \
        -e "s|^# db_connection = .*|db_connection = host=$pg dbname=smp user=_simplexsmp|" "$smp_ini"
    sed -i -e 's/^store_files = memory/store_files = database/' \
        -e "s|^# db_connection = .*|db_connection = host=$pg dbname=xftp user=_simplexxftp|" "$xftp_ini"
    grep -qx 'store_queues = database' "$smp_ini"
    grep -qx 'store_messages = database' "$smp_ini"
    grep -qx 'store_files = database' "$xftp_ini"
    grep -q '^db_connection = host=' "$smp_ini"
    grep -q '^db_connection = host=' "$xftp_ini"
fi
check_sandbox() {
    ps -axww -o uid=,stat=,pledge=,rtable=,comm= |
        awk -v uid="$(id -u "_simplex$1")" -v program="$1-server" -v count="$2" '
        $1 == uid && $NF == program {
            print
            if ($4 != 99 || $2 !~ /U/ || $3 !~ /(^|,)stdio(,|$)/ ||
                $3 ~ /(^|,)(error|exec|prot_exec|unveil)(,|$)/) exit 1
            if ($3 !~ /(^|,)inet(,|$)/) {
                if ($3 !~ /(^|,)sendfd(,|$)/ || $3 !~ /(^|,)recvfd(,|$)/) exit 1
                workers++
            }
            n++
        }
        END {if (n != count || workers != count - 1) exit 1}'
}
ready() {
    for _ in $(jot 60); do
        if route -T99 exec nc -z -w 1 127.0.0.1 "$1"; then return 0; fi
        sleep 1
    done
    echo "No listener on 127.0.0.1:$1" >&2
    exit 1
}
for relay in smp xftp; do
    cfg="/etc/simplex/$relay-server"
    for dir in "$cfg" "/var/simplex/$relay-server"; do
        [ "$(stat -f '%Su:%Lp' "$dir")" = "_simplex$relay:700" ]
    done
    [ "$(stat -f '%Su:%Lp' "$cfg/server.key")" = "_simplex$relay:600" ]
    install -m 644 "$cfg/fingerprint" "/home/simplextest/$relay.fp"
    rcctl enable "${relay}_server"
    services="${relay}_server $services"
    rcctl set "${relay}_server" rtable 99
    rcctl start "${relay}_server"
done
ready 5223
ready 8443
check_sandbox smp 1
check_sandbox xftp 1
before=$(sha256 "$smp_ini" "$xftp_ini" "$smp/fingerprint" "$xftp/fingerprint")
route -T99 exec su -l simplextest -c "test \"\$(id -R)\" = 99 && perl test-chat.pl $backend send"
rcctl restart smp_server
rcctl restart xftp_server
ready 5223
ready 8443
rcctl check smp_server
rcctl check xftp_server
check_sandbox smp 1
check_sandbox xftp 1
rcctl stop xftp_server
rcctl disable xftp_server
services=smp_server
# Exercise the experimental worker separately from the service defaults.
# Detach every standard descriptor from the guest SSH channel. Use the
# session PID for graceful shutdown, then bound the wait for both roles.
route -T99 exec su -s /bin/ksh _simplexxftp -c \
    'umask 077; export SIMPLEX_PRIVSEP=1; exec /usr/local/bin/xftp-server start --confirm-migrations up' \
    </dev/null >"$private/xftp.log" 2>&1 &
worker_session=$!
ready 8443
check_sandbox xftp 2
route -T99 exec su -l simplextest -c "test \"\$(id -R)\" = 99 && perl test-chat.pl $backend receive"
kill -TERM "$worker_session"
for _ in $(jot 15); do
    pgrep -T 99 -u _simplexxftp -x xftp-server >/dev/null || break
    sleep 1
done
if pgrep -T 99 -u _simplexxftp -x xftp-server; then
    echo "XFTP worker did not exit" >&2
    exit 1
fi
wait "$worker_session" || [ "$?" = 143 ]
rcctl stop smp_server
rcctl disable smp_server
services=
if [ "$backend" = postgresql ]; then
    su -s /bin/ksh _postgresql -c "cd $pg && /usr/local/bin/pg_ctl -D data -w stop"
    cluster=0
fi
ifconfig vether99 destroy
ifconfig lo99 destroy
network=0
pkg_delete "$pkg"
if pkg_info -qe "$pkg"; then exit 1; fi
for path in /usr/local/bin/simplex-chat /usr/local/bin/smp-server \
    /usr/local/bin/xftp-server /etc/rc.d/smp_server /etc/rc.d/xftp_server; do
    [ ! -e "$path" ] || exit 1
done
[ "$before" = "$(sha256 "$smp_ini" "$xftp_ini" "$smp/fingerprint" "$xftp/fingerprint")" ]
cmp /home/simplextest/sent.bin /home/simplextest/received.bin
printf 'Native package lifecycle passed for %s\n' "$pkg"
