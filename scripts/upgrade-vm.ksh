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
mkdir -p /root/.simplex-upgrade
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
    ((waited += 2))
    sleep 2
done
case "$1" in
stable)
    # syspatch status 2 means no patch is applicable; both 0 and 2 are success.
    # Capture both streams so failures remain visible in workflow logs, and
    # retry transient mirror or package failures before failing the job.
    log=/root/.simplex-upgrade/syspatch.log
    attempt=0
    while :; do
        ((attempt += 1))
        status=0
        syspatch >"$log" 2>&1 || status=$?
        cat "$log"
        if [ "$status" -eq 0 ] || [ "$status" -eq 2 ]; then
            break
        fi
        if [ "$attempt" -ge 3 ]; then
            echo "syspatch failed with status $status after $attempt attempts" >&2
            exit 1
        fi
        echo "syspatch attempt $attempt failed with status $status; retrying" >&2
        sleep 5
    done
    ;;
current)
    # -s selects snapshots and -n fetches/verifies the files and creates
    # /bsd.upgrade without rebooting; the delayed reboot below triggers the
    # one-shot upgrade on the next boot. Refuse to reboot without a verified
    # upgrade kernel. Retry transient mirror failures before failing.
    log=/root/.simplex-upgrade/sysupgrade.log
    attempt=0
    while :; do
        ((attempt += 1))
        status=0
        sysupgrade -s -n >"$log" 2>&1 || status=$?
        cat "$log"
        if [ "$status" -eq 0 ]; then
            break
        fi
        if [ "$attempt" -ge 3 ]; then
            echo "sysupgrade failed with status $status after $attempt attempts" >&2
            exit 1
        fi
        echo "sysupgrade attempt $attempt failed with status $status; retrying" >&2
        sleep 5
    done
    if [ -L /bsd.upgrade ] || [ ! -f /bsd.upgrade ] || [ ! -s /bsd.upgrade ]; then
        echo "sysupgrade did not create a regular non-empty /bsd.upgrade" >&2
        exit 1
    fi
    ;;
esac
# Let the vmactions shell close its SSH session and finish copyback before
# rebooting, including on slower emulated arm64 guests.
nohup ksh -c 'sleep 60; /sbin/reboot' \
    </dev/null >/root/.simplex-upgrade/reboot.log 2>&1 &
