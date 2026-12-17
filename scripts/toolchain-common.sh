#!/bin/sh
# Shared environment, target, and version checks for the private OpenBSD
# toolchain scripts. This file is sourced by the bootstrap, build, validation,
# and packaging scripts; it is not intended to be executed directly.

GHC_VERSION=9.14.2
GHC_BOOTSTRAP_VERSION=9.10.3
CABAL_VERSION=3.16.1.0

die() {
    printf '%s\n' "$*" >&2
    exit 1
}

require_tool() {
    command -v "$1" >/dev/null 2>&1 || die "Missing required tool: $1"
}

require_integer() {
    name=$1
    value=$2
    case $value in
    '' | *[!0-9]* | 0*) die "$name must be an integer from 1 to 99" ;;
    esac
    [ "${#value}" -le 2 ] || die "$name must be an integer from 1 to 99"
}

require_absolute_path() {
    name=$1
    value=$2
    case $value in
    /*) ;;
    *) die "$name must be an absolute path: $value" ;;
    esac
    [ "$value" != / ] || die "$name must not be the filesystem root"
}

file_sha256() {
    perl -MDigest::SHA -e '
        open my $fh, "<:raw", $ARGV[0] or die "open $ARGV[0]: $!\n";
        print Digest::SHA->new(256)->addfile($fh)->hexdigest;
    ' "$1"
}

clean_toolchain_env() {
    unset GHC_ENVIRONMENT GHC_PACKAGE_PATH GHC_TOP_DIR GHC_CHARENC \
        CABAL_CONFIG CABAL_DIR CABAL_STORE_DIR CABAL_BUILDDIR \
        PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR \
        LD_PRELOAD LD_LIBRARY_PATH XDG_CACHE_HOME XDG_CONFIG_HOME \
        XDG_DATA_HOME XDG_STATE_HOME || true
    PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
    export PATH
    LC_ALL=en_US.UTF-8
    TZ=UTC
    AUTOCONF_VERSION=2.71
    AUTOMAKE_VERSION=1.16
    export LC_ALL TZ AUTOCONF_VERSION AUTOMAKE_VERSION
}

toolchain_env() {
    [ -n "${HOME:-}" ] || die "HOME is not set"
    TOOLCHAIN_PREFIX=${TOOLCHAIN_PREFIX:-$HOME/simplex-toolchain}
    TOOLCHAIN_WORKDIR=${TOOLCHAIN_WORKDIR:-/var/tmp/simplex-toolchain-$(id -un)}
    TOOLCHAIN_CACHE=${TOOLCHAIN_CACHE:-$HOME/simplex-toolchain-cache}
    GHC_BUILD_JOBS=${GHC_BUILD_JOBS:-2}
    CABAL_BUILD_JOBS=${CABAL_BUILD_JOBS:-2}
    KEEP_BUILD_DIR=${KEEP_BUILD_DIR:-0}
    TOOLCHAIN_OFFLINE=${TOOLCHAIN_OFFLINE:-0}
    require_absolute_path TOOLCHAIN_PREFIX "$TOOLCHAIN_PREFIX"
    require_absolute_path TOOLCHAIN_WORKDIR "$TOOLCHAIN_WORKDIR"
    require_absolute_path TOOLCHAIN_CACHE "$TOOLCHAIN_CACHE"
    case $TOOLCHAIN_WORKDIR in
    "$TOOLCHAIN_PREFIX" | "$TOOLCHAIN_PREFIX"/*)
        die "TOOLCHAIN_WORKDIR must not be inside TOOLCHAIN_PREFIX"
        ;;
    esac
    case $TOOLCHAIN_PREFIX in
    "$TOOLCHAIN_WORKDIR" | "$TOOLCHAIN_WORKDIR"/*)
        die "TOOLCHAIN_PREFIX must not be inside TOOLCHAIN_WORKDIR"
        ;;
    esac
    require_integer GHC_BUILD_JOBS "$GHC_BUILD_JOBS"
    require_integer CABAL_BUILD_JOBS "$CABAL_BUILD_JOBS"
    case $KEEP_BUILD_DIR in
    0 | 1) ;;
    *) die "KEEP_BUILD_DIR must be 0 or 1" ;;
    esac
    case $TOOLCHAIN_OFFLINE in
    0 | 1) ;;
    *) die "TOOLCHAIN_OFFLINE must be 0 or 1" ;;
    esac
    export TOOLCHAIN_PREFIX TOOLCHAIN_WORKDIR TOOLCHAIN_CACHE \
        GHC_BUILD_JOBS CABAL_BUILD_JOBS KEEP_BUILD_DIR TOOLCHAIN_OFFLINE
}

require_openbsd_user() {
    [ "$(uname -s)" = OpenBSD ] || die "The toolchain must be built on OpenBSD"
    [ "$(id -u)" -ne 0 ] || die "Run the toolchain script as an unprivileged user"
}

toolchain_target() {
    require_tool machine
    require_tool sysctl
    require_tool uname
    detected_arch=$(machine)
    case $detected_arch in
    amd64 | arm64) ;;
    *) die "Unsupported architecture: $detected_arch" ;;
    esac
    TOOLCHAIN_ARCH=${TOOLCHAIN_ARCH:-$detected_arch}
    [ "$TOOLCHAIN_ARCH" = "$detected_arch" ] ||
        die "TOOLCHAIN_ARCH $TOOLCHAIN_ARCH does not match $detected_arch"
    release=$(uname -r)
    case $release in
    [0-9]*.[0-9]*) ;;
    *) die "Invalid OpenBSD release: $release" ;;
    esac
    kernel=$(sysctl -n kern.version)
    kernel_line=$(printf '%s\n' "$kernel" | sed -n '1p')
    case $kernel_line in
    *-current*)
        detected_channel=current
        ;;
    "OpenBSD 8.0"*)
        [ "$release" = 8.0 ] ||
            die "OpenBSD 8.0 stable is required for release $release"
        detected_channel=stable
        ;;
    *)
        die "An OpenBSD 8.0 release/stable or -current kernel is required"
        ;;
    esac
    TOOLCHAIN_CHANNEL=${TOOLCHAIN_CHANNEL:-$detected_channel}
    [ "$TOOLCHAIN_CHANNEL" = "$detected_channel" ] ||
        die "TOOLCHAIN_CHANNEL $TOOLCHAIN_CHANNEL does not match $detected_channel"
    TOOLCHAIN_RELEASE=$release
    export TOOLCHAIN_ARCH TOOLCHAIN_CHANNEL TOOLCHAIN_RELEASE
}

check_bootstrap_ghc() {
    require_tool ghc
    require_tool ghc-pkg
    bootstrap_version=$(ghc --numeric-version)
    [ "$bootstrap_version" = "$GHC_BOOTSTRAP_VERSION" ] ||
        die "Bootstrap GHC $GHC_BOOTSTRAP_VERSION is required, found $bootstrap_version"
}

check_toolchain_tools() {
    [ -x "$TOOLCHAIN_PREFIX/bin/ghc" ] ||
        die "Missing toolchain compiler: $TOOLCHAIN_PREFIX/bin/ghc"
    [ -x "$TOOLCHAIN_PREFIX/bin/ghc-pkg" ] ||
        die "Missing toolchain ghc-pkg: $TOOLCHAIN_PREFIX/bin/ghc-pkg"
    [ -x "$TOOLCHAIN_PREFIX/bin/cabal" ] ||
        die "Missing toolchain cabal: $TOOLCHAIN_PREFIX/bin/cabal"
    ghc_version=$("$TOOLCHAIN_PREFIX/bin/ghc" --numeric-version)
    [ "$ghc_version" = "$GHC_VERSION" ] ||
        die "Toolchain GHC $GHC_VERSION is required, found $ghc_version"
    cabal_version=$("$TOOLCHAIN_PREFIX/bin/cabal" --numeric-version)
    [ "$cabal_version" = "$CABAL_VERSION" ] ||
        die "Toolchain cabal-install $CABAL_VERSION is required, found $cabal_version"
}
