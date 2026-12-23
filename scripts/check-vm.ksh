#!/bin/ksh
set -eu

# Verify the guest after upgrade-vm.ksh has rebooted.
#
# upgrade-vm.ksh records kern.boottime before scheduling reboot. This check
# requires a changed boot time (proving the boot actually happened) and a kernel
# version matching the requested stable or -current channel. A non-zero status
# tells run-in-guest.pl to keep polling while the guest reconnects.
[ "$#" -eq 1 ] || exit 2
[ "$(uname -s)" = OpenBSD ]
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
[0-9]*.[0-9]*) ;;
*) echo "Invalid openbsd-stable version: $release" >&2; exit 2 ;;
esac
before=$(cat /root/.simplex-upgrade/boottime)
[ "$before" != "$(sysctl -n kern.boottime)" ]
kernel=$(sysctl -n kern.version)
case "$1:$kernel" in
current:OpenBSD\ *-current\ *) ;;
stable:*)
	case $kernel in
	"OpenBSD $release "* | "OpenBSD ${release}-stable "*) ;;
	*) exit 1 ;;
	esac
	;;
*) exit 1 ;;
esac
