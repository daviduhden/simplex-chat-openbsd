#!/bin/ksh
# Retry pkg_add for transient mirror or archive failures in disposable guests.
set -eu
[ "$#" -ge 1 ] || exit 2
attempt=1
while :; do
    status=0
    pkg_add "$@" || status=$?
    if [ "$status" -eq 0 ]; then
        exit 0
    fi
    if [ "$attempt" -ge 3 ]; then
        echo "pkg_add failed with status $status after $attempt attempts" >&2
        exit "$status"
    fi
    echo "pkg_add attempt $attempt failed with status $status; retrying" >&2
    (pkg_info -e 'partial-*' 2>/dev/null || true) | while IFS= read -r pkg; do
        if [ -n "$pkg" ]; then
            pkg_delete "$pkg" >/dev/null 2>&1 || true
        fi
    done
    sleep 5
    attempt=$((attempt + 1))
done
