#!/bin/ksh
set -eu

# Verify the guest after upgrade-vm.ksh has rebooted.
#
# upgrade-vm.ksh records kern.boottime before scheduling reboot. This check
# requires a changed boot time (proving the boot actually happened) and a kernel
# version matching the requested stable or -current channel. A non-zero status
# tells run-in-guest.pl to keep polling while the guest reconnects.
[ "$#" -eq 1 ] || exit 2
case $1 in stable | current) ;; *)
    echo "Invalid OpenBSD channel: $1" >&2; exit 2
    ;;
esac
[ "$(uname -s)" = OpenBSD ] || {
    echo "check-vm.ksh must run on OpenBSD" >&2
    exit 2
}
[ -s /root/.simplex-upgrade/boottime ] || {
    echo "Missing /root/.simplex-upgrade/boottime" >&2
    exit 2
}
release=$(awk -F '\t' '$1 == "openbsd-stable" { print $2; found = 1 }
	END { if (!found) exit 1 }' sources/versions.tsv) || {
    echo "Cannot read openbsd-stable from sources/versions.tsv" >&2
    exit 2
}
case $release in
[0-9]*\.[0-9]*) ;;
*)
    echo "Invalid openbsd-stable version: $release" >&2; exit 2
    ;;
esac
before=$(cat /root/.simplex-upgrade/boottime)
after=$(sysctl -n kern.boottime)
if [ "$before" = "$after" ]; then
    echo "Guest has not rebooted yet (boottime $after)" >&2
    exit 1
fi
kernel=$(sysctl -n kern.version)
case "$1:$kernel" in
current:OpenBSD\ *-current\ *) ;;
stable:*)
    case $kernel in
    "OpenBSD $release "* | "OpenBSD ${release}-stable "*) ;;
    *)
        echo "Kernel does not match stable $release: $kernel" >&2; exit 1
        ;;
    esac
    ;;
*)
    echo "Kernel does not match requested channel $1: $kernel" >&2; exit 1
    ;;
esac
