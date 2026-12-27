#!/bin/sh
# Run only on the dedicated signing runner after candidate validation.
set +x
set -eu
umask 077
[ "$#" = 1 ] && [ -f "$1" ] && [ ! -L "$1" ] || exit 2
: "${SIGNIFY_PACKAGE_KEY:?Missing package signing secret}"
private=$(mktemp -d "${RUNNER_TEMP:?}/signify.XXXXXXXX")
trap 'rm -f "$private/simplex-openbsd-pkg.sec" "$private/signed.tgz"; rmdir "$private"' EXIT
trap 'exit 1' HUP INT TERM
printf '%s\n' "$SIGNIFY_PACKAGE_KEY" > "$private/simplex-openbsd-pkg.sec"
unset SIGNIFY_PACKAGE_KEY
# OpenBSD pkg_sign's signify2 format embeds the signature in gzip.
signify-openbsd -zSn -s "$private/simplex-openbsd-pkg.sec" -m "$1" -x "$private/signed.tgz"
signify-openbsd -Vz -p docs/simplex-openbsd-pkg.pub -x "$private/signed.tgz" >/dev/null
chmod 644 "$private/signed.tgz"
mv "$private/signed.tgz" "$1"
cd "$(dirname "$1")"
name=$(basename "$1")
sha256sum --tag "$name" > "$name.sha256"
chmod 644 "$name.sha256"
