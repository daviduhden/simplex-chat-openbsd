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
        *-current-"$(machine)"-*) set -- -Dsnap -U ;;
        *-stable-"$(machine)"-*) set -- ;;
        *) exit 2 ;;
        esac
        set -- "$@" gmp libffi libiconv sqlcipher zstd
        if [ "$backend" = postgresql ]; then
            set -- "$@" postgresql-client postgresql-server postgresql-contrib
        fi
        /bin/ksh scripts/pkg-add-retry.sh "$@"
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
bad_store=/var/simplex/xftp-files-unsafe
root_store=/var/simplex/xftp-files-rootowned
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
    rm -rf "$bad_store" "$root_store" "$private"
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
su -s /bin/ksh _simplexsmp -c 'umask 077; /usr/local/bin/smp-server init --yes --accept-reports off --no-password --disable-web -n 127.0.0.1' >/dev/null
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
# Each probe must fail at the intended guard. A signal, an early
# configuration error, or a timeout is a test failure.
reject_start() {
    status=0
    timeout -k 2s 20s route -T99 exec su -s /bin/ksh "_simplex$1" -c \
        "umask 077; export $2; exec /usr/local/bin/$1-server start --confirm-migrations up" \
        </dev/null >"$private/rejection" 2>&1 || status=$?
    if [ "$status" != 1 ] || ! grep -Fq "$3" "$private/rejection"; then
        echo "$1-server failed rejection test for $2 (status $status)" >&2
        exit 1
    fi
}
reject_start xftp SIMPLEX_PRIVSEP=invalid 'SIMPLEX_PRIVSEP must be 0 or 1'
probe=/var/simplex/rejected-config
install -d -m 755 "$probe"
ln -s /var/simplex/xftp-files "$probe/link"
probe_ini() {
    sed "$2" "$1" >"$private/rejected.ini"
    install -o root -g "_simplex$3" -m 440 "$private/rejected.ini" "$probe/${1##*/}"
}
probe_ini "$xftp_ini" 's|^path = .*|path = /var/simplex/xftp-server|' xftp
reject_start xftp "SIMPLEX_PRIVSEP=1 XFTP_SERVER_CFG_PATH=$probe" \
    'SIMPLEX_PRIVSEP requires the [FILES] path to be separate'
probe_ini "$xftp_ini" "s|^path = .*|path = $probe/link|" xftp
reject_start xftp "SIMPLEX_PRIVSEP=1 XFTP_SERVER_CFG_PATH=$probe" \
    'file-store path must be canonical and must not traverse symlinks'
install -d -m 755 -o _simplexxftp -g _simplexxftp "$bad_store"
probe_ini "$xftp_ini" "s|^path = .*|path = $bad_store|" xftp
reject_start xftp "SIMPLEX_PRIVSEP=1 XFTP_SERVER_CFG_PATH=$probe" \
    'file-store root must not grant group, other or set-ID permissions'
install -d -m 700 -o root -g wheel "$root_store"
probe_ini "$xftp_ini" "s|^path = .*|path = $root_store|" xftp
reject_start xftp "SIMPLEX_PRIVSEP=1 XFTP_SERVER_CFG_PATH=$probe" \
    'file-store root is not owned by the service user'
rm -rf "$bad_store" "$root_store"
if [ "$backend" = postgresql ]; then
    for relay in smp xftp; do
        reject_start "$relay" PGSERVICE=invalid 'PostgreSQL service files are not supported'
        for port in 0 65536 invalid; do
            reject_start "$relay" "PGPORT=$port" 'Invalid PostgreSQL port in connection settings'
        done
        case "$relay" in
        smp) ini=$smp_ini override=SMP_SERVER_CFG_PATH ;;
        xftp) ini=$xftp_ini override=XFTP_SERVER_CFG_PATH ;;
        esac
        probe_ini "$ini" "s|host=$pg |host=/var/simplex/../pg |" "$relay"
        reject_start "$relay" "$override=$probe" 'Invalid PostgreSQL Unix socket host'
    done
fi
rm -rf "$probe"

# Drive the installed worker over its private socket protocol. Keep
# the fixture and all IPC endpoints under the XFTP account.
route -T99 exec su -s /bin/ksh _simplexxftp -c 'umask 077; exec perl -' <<'PERL'
use strict;
use warnings;
use Socket qw(AF_UNIX SOCK_STREAM);
use Fcntl qw(F_SETFD);
use File::Temp qw(tempdir);
alarm 30;
my $dir = tempdir('/tmp/simplex-worker.XXXXXXXX', CLEANUP => 1);
my $root = "$dir/store";
mkdir $root or die $!;
mkdir "$root/nested" or die $!;
for my $file ("$dir/outside", "$root/nested/file") {
    open my $fh, '>', $file or die $!;
    print {$fh} "sentinel\n" or die $!;
    close $fh or die $!;
}
symlink 'nested/file', "$root/link" or die $!;
symlink 'nested', "$root/alias" or die $!;
socketpair(my $parent, my $child, AF_UNIX, SOCK_STREAM, 0) or die $!;
my $pid = fork // die $!;
if (!$pid) {
    close $parent;
    fcntl($child, F_SETFD, 0) or die $!;
    # Exercise the worker runtime and IPC with two capabilities.
    exec '/usr/local/bin/xftp-server', '+RTS', '-N2', '-RTS',
        '--privsep-file-worker', fileno($child), $root;
    die $!;
}
close $child;
sub read_exact {
    my ($length) = @_;
    my $buf = '';
    while (length($buf) < $length) {
        sysread($parent, $buf, $length - length($buf), length($buf))
            or die "Short IPC reply\n";
    }
    return $buf;
}
sub exchange {
    my ($kind, $payload, $expected, $value) = @_;
    my $frame = pack('a4C4N', 'SXPI', 1, $kind, 0, 0, length $payload) . $payload;
    syswrite($parent, $frame) == length($frame) or die "Short IPC write\n";
    my ($magic, $version, $reply, $flags, $reserved, $size) =
        unpack('a4C4N', read_exact(12));
    die "Invalid IPC reply for request $kind\n" unless $magic eq 'SXPI' &&
        $version == 1 && $reply == $expected && !$flags && !$reserved && $size <= 512;
    my $body = read_exact($size);
    die "Invalid IPC body\n" if defined($value) && $body ne $value;
}
exchange(1, 'SXFTW1', 2, 'SXFTW1');
exchange(13, 'nested/file', 14, "\x01");
for my $path ('../outside', "$dir/outside", 'nested//file', './link',
              "bad\0name", 'link', 'alias/file', 'nested') {
    exchange(10, $path, 255);
}
exchange(15, '../outside', 255);
exchange(15, 'link', 16, '');
die "Unsafe unlink\n" if -l "$root/link" || !-f "$dir/outside" || !-f "$root/nested/file";
exchange(15, 'nested/file', 16, '');
exchange(13, 'nested/file', 14, "\x00");
# A payload above the binding limit must close the channel immediately.
syswrite($parent, pack('a4C4N', 'SXPI', 1, 13, 0, 0, 65537)) == 12 or die $!;
my $end = sysread($parent, my $byte, 1);
die "Expected IPC shutdown\n" unless defined($end) && $end == 0;
waitpid($pid, 0) == $pid && $? != 0
    or die "Worker did not fail closed on an oversized frame\n";
print "XFTP worker IPC checks passed\n";
PERL

# Verify clean EOF exits normally while a truncated frame fails closed.
route -T99 exec su -s /bin/ksh _simplexxftp -c 'umask 077; exec perl -' <<'PERL'
use strict;
use warnings;
use Socket qw(AF_UNIX SOCK_STREAM);
use Fcntl qw(F_SETFD);
use File::Temp qw(tempdir);
alarm 30;
my $dir = tempdir('/tmp/simplex-worker-eof.XXXXXXXX', CLEANUP => 1);
my $root = "$dir/store";
mkdir $root or die $!;
sub start_worker {
    my ($parent_ref) = @_;
    socketpair(my $parent, my $child, AF_UNIX, SOCK_STREAM, 0) or die $!;
    my $pid = fork // die $!;
    if (!$pid) {
        close $parent;
        fcntl($child, F_SETFD, 0) or die $!;
        exec '/usr/local/bin/xftp-server', '+RTS', '-N2', '-RTS',
            '--privsep-file-worker', fileno($child), $root;
        die $!;
    }
    close $child;
    $$parent_ref = $parent;
    return $pid;
}
sub read_exact {
    my ($sock, $length) = @_;
    my $buf = '';
    while (length($buf) < $length) {
        sysread($sock, $buf, $length - length($buf), length($buf))
            or die "Short IPC reply\n";
    }
    return $buf;
}
sub handshake {
    my ($sock) = @_;
    my $hello = pack('a4C4N', 'SXPI', 1, 1, 0, 0, 6) . 'SXFTW1';
    syswrite($sock, $hello) == length($hello) or die "Short IPC write\n";
    my ($magic, $version, $reply, $flags, $reserved, $size) =
        unpack('a4C4N', read_exact($sock, 12));
    die "Invalid handshake reply\n" unless $magic eq 'SXPI' && $version == 1 &&
        $reply == 2 && !$flags && !$reserved && $size == 6;
    die "Invalid handshake body\n" unless read_exact($sock, $size) eq 'SXFTW1';
}
my $parent;
my $pid = start_worker(\$parent);
handshake($parent);
close $parent;
waitpid($pid, 0) == $pid && $? == 0
    or die "Clean EOF did not exit the worker successfully\n";
$pid = start_worker(\$parent);
handshake($parent);
# Complete a header claiming 4 payload bytes, send 2, then close.
my $partial = pack('a4C4N', 'SXPI', 1, 13, 0, 0, 4) . 'xy';
syswrite($parent, $partial) == length($partial) or die "Short IPC write\n";
close $parent;
waitpid($pid, 0) == $pid && $? != 0
    or die "Truncated frame did not fail closed\n";
print "XFTP worker EOF checks passed\n";
PERL

check_sandbox() {
    ps -axww -o pid=,ppid=,uid=,stat=,pledge=,rtable=,comm= |
        awk -v uid="$(id -u "_simplex$1")" -v program="$1-server" \
            -v count="$2" -v backend="$backend" '
        function exact(actual, expected,    i, words, n) {
            n = split(expected, words, ",")
            for (i = 1; i <= n; i++)
                if (!index("," actual ",", "," words[i] ",")) return 0
            return split(actual, words, ",") == n
        }
        BEGIN {
            base = "stdio,rpath,wpath,cpath"
            server = base ",inet,dns"
            if (backend == "postgresql" || count == 2) server = server ",unix"
            if (count == 2) server = server ",recvfd"
            worker = base ",unix,sendfd"
        }
        $NF == program {
            print
            if (NF != 7 || $3 != uid || $6 != 99 || $4 !~ /p/ || $4 !~ /U/) exit 1
            if (exact($5, server)) parent = $1
            else if (count == 2 && exact($5, worker)) child_of = $2
            else exit 1
            n++
        }
        END {if (n != count || !parent || (count == 2 && child_of != parent)) exit 1}'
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
# Run the split parent with two RTS capabilities while the default rc.d
# services use the compiled single-capability default. Detach every standard
# descriptor from the guest SSH channel. Use the session PID for graceful
# shutdown, then bound the wait for both roles.
route -T99 exec su -s /bin/ksh _simplexxftp -c \
    'umask 077; export SIMPLEX_PRIVSEP=1; exec /usr/local/bin/xftp-server +RTS -N2 -RTS start --confirm-migrations up' \
    </dev/null >"$private/xftp.log" 2>&1 &
worker_session=$!
ready 8443
check_sandbox xftp 2
route -T99 exec su -l simplextest -c "test \"\$(id -R)\" = 99 && perl test-chat.pl $backend receive"
check_sandbox smp 1
check_sandbox xftp 2
kill -TERM "$worker_session"
for _ in $(jot 15); do
    pgrep -T 99 -u _simplexxftp -x xftp-server >/dev/null || break
    sleep 1
done
if pgrep -T 99 -u _simplexxftp -x xftp-server; then
    echo "XFTP worker did not exit" >&2
    exit 1
fi
if ! wait "$worker_session"; then
    echo "XFTP server did not stop cleanly" >&2
    exit 1
fi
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
