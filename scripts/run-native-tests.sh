#!/bin/sh
set -eu

# Validate the private toolchain and, when SIMPLEX_BIN_DIR is set, all
# three executables. Distribution builds require both checks.

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=scripts/toolchain-common.sh
. "$script_dir/toolchain-common.sh"

toolchain_env
require_openbsd_user
toolchain_target
clean_toolchain_env
check_toolchain_tools

sh "$script_dir/validate-toolchain.sh"

if [ -n "${SIMPLEX_BIN_DIR:-}" ]; then
    require_tool ldd
    require_tool timeout
    binary_dir=$(canonical_path SIMPLEX_BIN_DIR "$SIMPLEX_BIN_DIR") || exit 1
    [ -d "$binary_dir" ] || die "Missing SimpleX binary directory: $binary_dir"
    for program in simplex-chat smp-server xftp-server; do
        [ -x "$binary_dir/$program" ] ||
            die "Missing SimpleX binary: $binary_dir/$program"
        expected=$MQ_VERSION
        if [ "$program" = simplex-chat ]; then expected=$CHAT_VERSION; fi
        version=$("$binary_dir/$program" --version 2>&1)
        printf '%s\n' "$version" |
            grep -Eq "(^|[^0-9.])$(printf '%s' "$expected" | sed 's/\./\\./g')([^0-9.]|$)" ||
            die "Unexpected version for $program: $version"
        "$binary_dir/$program" --help >/dev/null
        ldd_output=$(ldd "$binary_dir/$program") ||
            die "ldd failed for $binary_dir/$program"
        printf '%s\n' "$ldd_output" |
            grep -qiE 'not found|cannot load' &&
            die "Unresolved library in $binary_dir/$program"
    done
    if probe_output=$(timeout -k 5s 10s "$binary_dir/xftp-server" --privsep-file-worker 0 /tmp \
        </dev/null 2>&1); then
        status=0
    else
        status=$?
    fi
    [ "$status" -ne 0 ] ||
        die "xftp-server accepted an invalid private file worker descriptor"
    case $status in
    124 | 137 | 143)
        die "xftp-server timed out on invalid private file worker descriptor"
        ;;
    126 | 127)
        die "xftp-server could not be executed for private file worker validation (status $status)"
        ;;
    1)
        printf '%s\n' "$probe_output" |
            grep -Fqx 'Error: invalid private file worker descriptor.' ||
            die "xftp-server rejected an invalid private file worker descriptor with unexpected output: $probe_output"
        ;;
    *)
        die "xftp-server failed unexpectedly on invalid private file worker descriptor (status $status)"
        ;;
    esac
    printf 'Native SimpleX binary smoke checks passed in %s\n' "$binary_dir"
fi

printf 'Native toolchain validation passed for %s/%s\n' \
    "$TOOLCHAIN_CHANNEL" "$TOOLCHAIN_ARCH"
