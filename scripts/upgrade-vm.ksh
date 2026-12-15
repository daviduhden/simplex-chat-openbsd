#!/bin/ksh
set -eu

# Prepare the disposable OpenBSD guest for the requested release channel.
#
# Must run as root inside OpenBSD. It records kern.boottime for check-vm.ksh,
# applies available stable patches (syspatch status 2 means no additional patch
# was installed), or fetches and verifies a -current snapshot with
# sysupgrade -s -n, then schedules a reboot after the helper's SSH session has
# had time to close. Only disposable workflow guests should run this script.
[ "$#" -eq 1 ] || exit 2
[ "$(id -u)" -eq 0 ] && [ "$(uname -s)" = OpenBSD ] || exit 1
case "$1" in stable | current) ;; *) exit 2 ;; esac
umask 077
mkdir /root/.simplex-upgrade
# Record the previous boot time so the post-reboot check can prove a new boot.
sysctl -n kern.boottime >/root/.simplex-upgrade/boottime
# The builder image starts /usr/libexec/reorder_kernel in the background on
# first boot. syspatch refuses to run while that relink is active, so wait for
# it to finish before selecting a patch level or scheduling the reboot.
waited=0
while pgrep -U 0 -qxf '/bin/ksh .*reorder_kernel$'; do
	[ "$waited" -lt 300 ] || {
		echo "reorder_kernel did not finish within 300 seconds" >&2
		exit 1
	}
	waited=$((waited + 2))
	sleep 2
done
case "$1" in
stable)
	# syspatch status 2 means no patch is applicable; both 0 and 2 are success.
	status=0
	syspatch || status=$?
	[ "$status" -eq 0 ] || [ "$status" -eq 2 ]
	;;
current)
	# -s selects snapshots and -n fetches/verifies the files and creates
	# /bsd.upgrade without rebooting; the delayed reboot below triggers the
	# one-shot upgrade on the next boot.
	sysupgrade -s -n
	;;
esac
# Let the vmactions shell close its SSH session before rebooting.
nohup ksh -c 'sleep 15; /sbin/reboot' \
	</dev/null >/root/.simplex-upgrade/reboot.log 2>&1 &
