#!/bin/sh
set -eu

# Verify and restore exactly one packaged toolchain archive into a new private
# prefix. The archive and its OpenBSD sha256(1) manifest must be the only two
# files in the artifact directory, and archive member names are checked before
# extraction.

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=scripts/toolchain-common.sh
. "$script_dir/toolchain-common.sh"

umask 077
if [ "$#" -ne 2 ]; then
    die "Usage: $0 ARTIFACT_DIR NEW_PREFIX"
fi
require_tool sha256
require_tool tar
artifact_dir=$(canonical_path ARTIFACT_DIR "$1") || exit 1
prefix=$(canonical_path TOOLCHAIN_PREFIX "$2") || exit 1
[ -d "$artifact_dir" ] || die "Missing toolchain artifact directory: $artifact_dir"
[ ! -e "$prefix" ] && [ ! -L "$prefix" ] ||
    die "Toolchain prefix already exists: $prefix"

set -- "$artifact_dir"/toolchain-openbsd-*.tar.gz
[ "$#" -eq 1 ] && [ -f "$1" ] && [ ! -L "$1" ] ||
    die "Expected exactly one toolchain archive in $artifact_dir"
archive=$1
manifest="$archive.sha256"
[ -f "$manifest" ] && [ ! -L "$manifest" ] ||
    die "Missing toolchain checksum manifest: $manifest"

# Artifact directories may contain only the archive and its checksum manifest.
for file in "$artifact_dir"/* "$artifact_dir"/.[!.]* "$artifact_dir"/..?*; do
    [ -e "$file" ] || [ -L "$file" ] || continue
    [ "$file" = "$archive" ] || [ "$file" = "$manifest" ] ||
        die "Unexpected file in toolchain artifact directory: $file"
    [ -f "$file" ] && [ ! -L "$file" ] ||
        die "Toolchain artifact entry is not a regular file: $file"
done

(
    cd "$artifact_dir"
    sha256 -C "$(basename "$manifest")" "$(basename "$archive")"
)

listing=$(tar -tzf "$archive")
[ -n "$listing" ] || die "Empty toolchain archive: $archive"
old_ifs=$IFS
IFS='
'
for member in $listing; do
    case $member in
    /* | '' | *'..'* | *'//'*)
        die "Unsafe toolchain archive member: $member"
        ;;
    esac
done
IFS=$old_ifs

prefix_parent=$(dirname "$prefix")
mkdir -p "$prefix_parent"
cleanup_prefix() {
    rm -rf "$prefix"
}
trap cleanup_prefix EXIT HUP INT TERM
mkdir "$prefix"
tar -xzf "$archive" -C "$prefix"
trap - EXIT HUP INT TERM
