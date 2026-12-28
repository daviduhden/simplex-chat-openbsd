#!/bin/sh
# Replay immutable inputs on the Linux coordinator before booting a guest.
set -eu
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
printf '%s\n' '#!/bin/sh' 'exec curl --proto =https -fsSL "$@"' >"$work/bin/ftp"
chmod 755 "$work/bin/ftp"
export PATH="$work/bin:$PATH"
index_state=$(sed -n 's/^index-state:[[:space:]]*//p' sources/common.project)
[ -n "$index_state" ] || {
    echo "Missing index-state in sources/common.project" >&2
    exit 1
}
for backend in sqlite postgresql; do
    for profile in chat mq; do
        tree="$work/$profile-$backend"
        perl scripts/prepare-sources.pl "$profile" "$tree" "$work/cache" "$backend"
        case "$profile" in chat) pkg=simplex-chat ;; mq) pkg=simplexmq ;; esac
        grep -Fx "test-suite $pkg-test" "$tree/main/$pkg.cabal"
        grep -Fx 'test-suite openbsd-tests' "$tree/haskell-openbsd/openbsd.cabal"
        grep -Fq 'System.OpenBSD.Ipc' "$tree/haskell-openbsd/openbsd.cabal"
        test -s "$tree/haskell-openbsd/cbits/ipc.c"
        test -s "$tree/haskell-openbsd/src/System/OpenBSD/Ipc.hs"
        grep -Fq 'import System.OpenBSD.Ipc' "$tree/haskell-openbsd/src/System/OpenBSD.hs"
        test -s "$tree/main/tests/Test.hs"
        test -s "$tree/haskell-openbsd/test/Spec.hs"
        grep -Fq 'ipcFrameTest' "$tree/haskell-openbsd/test/Spec.hs"
        grep -Fqx "index-state: $index_state" "$tree/main/cabal.project.local"
        grep -F "$pkg-test" docs/development/testing.md
        grep -F 'openbsd-tests' docs/development/testing.md
    done
done
for channel in stable current; do
    perl scripts/prepare-toolchain.pl "$work/$channel" "$work/cache" "$channel" amd64
done
