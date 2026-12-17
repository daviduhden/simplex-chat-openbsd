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
before=$(cat /root/.simplex-upgrade/boottime)
[ "$before" != "$(sysctl -n kern.boottime)" ]
case "$1:$(sysctl -n kern.version)" in
current:OpenBSD\ *-current\ *) ;;
stable:OpenBSD\ 8.0\ * | stable:OpenBSD\ 8.0-stable\ *) ;;
*) exit 1 ;;
esac
