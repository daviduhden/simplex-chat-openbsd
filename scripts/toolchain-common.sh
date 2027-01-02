#!/bin/sh
# Shared environment, target, and version checks for the private OpenBSD
# toolchain scripts. This file is sourced by the bootstrap, build, validation,
# and packaging scripts; it is not intended to be executed directly.

# Resolve the pinned versions from the repository manifest. Every caller sets
# script_dir to its absolute directory before sourcing this file.
if [ -z "${script_dir:-}" ]; then
    printf '%s\n' "toolchain-common.sh requires script_dir to be set" >&2
    exit 1
fi
versions_file="$script_dir/../sources/versions.tsv"
[ -f "$versions_file" ] || {
    printf 'Missing version manifest: %s\n' "$versions_file" >&2
    exit 1
}

version_value() {
    awk -F '\t' -v key="$1" '
        NF != 2 || $1 !~ /^[A-Za-z0-9][A-Za-z0-9._-]*$/ ||
            $2 !~ /^[0-9][A-Za-z0-9._-]*$/ { invalid = 1 }
        $1 == key { if (found++) duplicate = 1; value = $2 }
        END {
            if (invalid || duplicate || found != 1 || value == "") exit 1
            print value
        }
    ' "$versions_file"
}

# shellcheck disable=SC2034
CHAT_VERSION=$(version_value chat) || exit 1
# shellcheck disable=SC2034
MQ_VERSION=$(version_value mq) || exit 1
GHC_VERSION=$(version_value ghc) || exit 1
GHC_BOOTSTRAP_VERSION=$(version_value ghc-bootstrap) || exit 1
CABAL_VERSION=$(version_value cabal-install) || exit 1
OPENBSD_STABLE_RELEASE=$(version_value openbsd-stable) || exit 1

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

# Validate an absolute path lexically and reject "." / ".." components,
# trailing slashes, repeated slashes, and symlinks on any existing path
# component. Prints the canonical lexical path.
canonical_path() {
    name=$1
    value=$2
    require_absolute_path "$name" "$value"
    perl -e '
        my ($name, $path) = @ARGV;
        die "$name must not contain repeated separators: $path\n"
          if $path =~ m{//};
        die "$name must not end with a separator: $path\n"
          if $path =~ m{/\z};
        my @parts;
        for my $part (split m{/}, $path) {
            next if $part eq "";
            die "$name must not contain . or .. components: $path\n"
              if $part eq "." || $part eq "..";
            push @parts, $part;
        }
        die "$name must name a path below the filesystem root: $path\n"
          unless @parts;
        my $canonical = "/" . join("/", @parts);
        my $current = "";
        for my $part (@parts) {
            $current .= "/$part";
            die "$name must not contain a symlink component: $current\n"
              if -l $current;
        }
        print $canonical;
    ' "$name" "$value"
}

file_sha256() {
    perl -MDigest::SHA -e '
        open my $fh, "<:raw", $ARGV[0] or die "open $ARGV[0]: $!\n";
        print Digest::SHA->new(256)->addfile($fh)->hexdigest;
    ' "$1"
}

# Hash every entry in the installed toolchain prefix except the validation
# marker itself, so validation and packaging detect post-validation changes
# to compiler libraries, RTS archives, documents, and unexpected files.
toolchain_runtime_digest() {
    perl -MDigest::SHA -MFile::Find -e '
        use strict;
        use warnings;
        my $root = shift;
        my @entries;
        find(
            {
                no_chdir => 1,
                wanted   => sub {
                    my $path = $File::Find::name;
                    return if $path eq $root;
                    my $rel  = substr( $path, length($root) + 1 );
                    return if $rel eq "share/simplex-toolchain/validated.info";
                    push @entries, $rel;
                }
            },
            $root
        );
        die "No toolchain files found under $root\n" unless @entries;
        my $all = Digest::SHA->new(256);
        for my $rel ( sort @entries ) {
            my $path = "$root/$rel";
            my $digest;
            if ( -d $path && !-l $path ) {
                $digest = "dir";
            }
            elsif ( -l $path ) {
                my $target = readlink $path;
                die "readlink $path: $!\n" unless defined $target;
                $digest = "symlink:" . $target;
            }
            elsif ( -f $path ) {
                open my $fh, "<:raw", $path or die "open $path: $!\n";
                $digest = Digest::SHA->new(256)->addfile($fh)->hexdigest;
                close $fh or die "close $path: $!\n";
            }
            else {
                die "Unsupported filesystem entry in toolchain: $path\n";
            }
            $all->add( $rel . "\0" . $digest . "\n" );
        }
        print $all->hexdigest;
    ' "$1"
}

clean_toolchain_env() {
    unset GHC_ENVIRONMENT GHC_PACKAGE_PATH GHC_TOP_DIR GHC_CHARENC \
        CABAL_CONFIG CABAL_DIR CABAL_STORE_DIR CABAL_BUILDDIR CABAL_PROJECT \
        CABAL_HTTP_PROXY CABAL_HTTPS_PROXY \
        PKG_CONFIG PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR \
        CPATH LIBRARY_PATH CC CXX CFLAGS CXXFLAGS CPPFLAGS LDFLAGS \
        HTTP_PROXY http_proxy HTTPS_PROXY https_proxy ALL_PROXY all_proxy \
        NO_PROXY no_proxy \
        LD_PRELOAD LD_LIBRARY_PATH XDG_CACHE_HOME XDG_CONFIG_HOME \
        XDG_DATA_HOME XDG_STATE_HOME TMPDIR \
        GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY \
        GIT_COMMON_DIR || true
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
    umask 077
    TOOLCHAIN_PREFIX=${TOOLCHAIN_PREFIX:-$HOME/simplex-toolchain}
    TOOLCHAIN_WORKDIR=${TOOLCHAIN_WORKDIR:-/var/tmp/simplex-toolchain-$(id -un)}
    TOOLCHAIN_CACHE=${TOOLCHAIN_CACHE:-$HOME/simplex-toolchain-cache}
    GHC_BUILD_JOBS=${GHC_BUILD_JOBS:-2}
    CABAL_BUILD_JOBS=${CABAL_BUILD_JOBS:-2}
    KEEP_BUILD_DIR=${KEEP_BUILD_DIR:-0}
    TOOLCHAIN_OFFLINE=${TOOLCHAIN_OFFLINE:-0}
    TOOLCHAIN_PREFIX=$(canonical_path TOOLCHAIN_PREFIX "$TOOLCHAIN_PREFIX") ||
        exit 1
    TOOLCHAIN_WORKDIR=$(canonical_path TOOLCHAIN_WORKDIR "$TOOLCHAIN_WORKDIR") ||
        exit 1
    TOOLCHAIN_CACHE=$(canonical_path TOOLCHAIN_CACHE "$TOOLCHAIN_CACHE") ||
        exit 1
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
    case $TOOLCHAIN_CACHE in
    "$TOOLCHAIN_PREFIX" | "$TOOLCHAIN_PREFIX"/*)
        die "TOOLCHAIN_CACHE must not be inside TOOLCHAIN_PREFIX"
        ;;
    "$TOOLCHAIN_WORKDIR" | "$TOOLCHAIN_WORKDIR"/*)
        die "TOOLCHAIN_CACHE must not be inside TOOLCHAIN_WORKDIR"
        ;;
    esac
    case $TOOLCHAIN_PREFIX in
    "$TOOLCHAIN_CACHE" | "$TOOLCHAIN_CACHE"/*)
        die "TOOLCHAIN_PREFIX must not be inside TOOLCHAIN_CACHE"
        ;;
    esac
    case $TOOLCHAIN_WORKDIR in
    "$TOOLCHAIN_CACHE" | "$TOOLCHAIN_CACHE"/*)
        die "TOOLCHAIN_WORKDIR must not be inside TOOLCHAIN_CACHE"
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

# The work directory survives separate bootstrap, build and validation
# commands. Check each component before descending. A sticky shared parent
# such as /var/tmp protects an entry owned by this user against replacement.
toolchain_private_workdir() {
    perl -Mstrict -Mwarnings -MErrno=ENOENT -MFcntl=:mode -e '
        my ($work) = @ARGV;
        die "Invalid toolchain work directory\n"
          unless $work =~ m{\A/[^/]} && $work !~ m{(?:\A|/)\.{1,2}(?:/|\z)|//|/\z};
        my $path = "";
        for my $part (split m{/}, $work) {
            next if $part eq "";
            $path .= "/$part";
            my @st = lstat $path;
            if (!@st) {
                die "Cannot inspect work path $path: $!\n" unless $! == ENOENT;
                mkdir $path, 0700 or die "Cannot create work path $path: $!\n";
                @st = lstat $path;
            }
            die "Unsafe work path component: $path\n"
              unless @st && S_ISDIR($st[2]) && ($st[4] == 0 || $st[4] == $>);
            if ($path eq $work) {
                die "Work directory must belong to the builder and have mode 0700: $path\n"
                  unless $st[4] == $> && ($st[2] & 07777) == 0700;
            }
            elsif (($st[2] & 0022) && !($st[2] & 01000)) {
                die "Unprotected writable parent: $path\n";
            }
        }
    ' "$1"
}

require_openbsd_user() {
    [ "$(uname -s)" = OpenBSD ] || die "The toolchain must be built on OpenBSD"
    [ "$(id -u)" -ne 0 ] || die "Run the toolchain script as an unprivileged user"
    toolchain_private_workdir "$TOOLCHAIN_WORKDIR" ||
        die "Cannot secure TOOLCHAIN_WORKDIR"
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
    "OpenBSD $OPENBSD_STABLE_RELEASE"*)
        [ "$release" = "$OPENBSD_STABLE_RELEASE" ] ||
            die "OpenBSD $OPENBSD_STABLE_RELEASE stable is required for release $release"
        detected_channel=stable
        ;;
    *)
        die "An OpenBSD $OPENBSD_STABLE_RELEASE release/stable or -current kernel is required"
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

check_ghc_tool() {
    [ -x "$TOOLCHAIN_PREFIX/bin/ghc" ] ||
        die "Missing toolchain compiler: $TOOLCHAIN_PREFIX/bin/ghc"
    [ -x "$TOOLCHAIN_PREFIX/bin/ghc-pkg" ] ||
        die "Missing toolchain ghc-pkg: $TOOLCHAIN_PREFIX/bin/ghc-pkg"
    [ -x "$TOOLCHAIN_PREFIX/bin/ghci" ] ||
        die "Missing toolchain ghci: $TOOLCHAIN_PREFIX/bin/ghci"
    ghc_version=$("$TOOLCHAIN_PREFIX/bin/ghc" --numeric-version)
    [ "$ghc_version" = "$GHC_VERSION" ] ||
        die "Toolchain GHC $GHC_VERSION is required, found $ghc_version"
}

check_toolchain_tools() {
    check_ghc_tool
    [ -x "$TOOLCHAIN_PREFIX/bin/cabal" ] ||
        die "Missing toolchain cabal: $TOOLCHAIN_PREFIX/bin/cabal"
    cabal_version=$("$TOOLCHAIN_PREFIX/bin/cabal" --numeric-version)
    [ "$cabal_version" = "$CABAL_VERSION" ] ||
        die "Toolchain cabal-install $CABAL_VERSION is required, found $cabal_version"
}

verify_bootstrap_tarballs() {
    consumer=$1
    directory=$2
    manifest="$script_dir/../sources/bootstrap.tsv"
    [ -d "$directory" ] || die "Missing bootstrap tarball directory: $directory"
    expected=$(awk -F '\t' -v prefix="$consumer/" '
        index($1, prefix) == 1 { count++ }
        END { print count + 0 }
    ' "$manifest")
    [ "$expected" -gt 0 ] || die "No bootstrap records for $consumer"
    actual=0
    for entry in "$directory"/* "$directory"/.[!.]* "$directory"/..?*; do
        [ -e "$entry" ] || [ -L "$entry" ] || continue
        [ -f "$entry" ] && [ ! -L "$entry" ] ||
            die "Unexpected non-regular bootstrap entry: $entry"
        actual=$((actual + 1))
    done
    [ "$actual" -eq "$expected" ] ||
        die "Unexpected file count in $directory: expected $expected, found $actual"
    while IFS='	' read -r destination digest _; do
        case $destination in
        "$consumer"/*)
            name=${destination#"$consumer"/}
            [ -f "$directory/$name" ] && [ ! -L "$directory/$name" ] ||
                die "Missing bootstrap tarball: $directory/$name"
            actual_digest=$(file_sha256 "$directory/$name")
            [ "$actual_digest" = "$digest" ] ||
                die "Bootstrap tarball digest mismatch: $directory/$name"
            ;;
        esac
    done <"$manifest"
}

check_prepared_info() {
    info="$TOOLCHAIN_WORKDIR/prepared.info"
    [ -f "$info" ] || die "Missing prepared.info; run bootstrap-toolchain.sh first"
    for expected in \
        "GHC: $GHC_VERSION" \
        "cabal-install: $CABAL_VERSION" \
        "Bootstrap GHC: $GHC_BOOTSTRAP_VERSION" \
        "OpenBSD: $TOOLCHAIN_RELEASE $TOOLCHAIN_CHANNEL" \
        "Architecture: $TOOLCHAIN_ARCH"; do
        grep -Fqx "$expected" "$info" ||
            die "prepared.info does not match this build target: expected '$expected'"
    done
}
