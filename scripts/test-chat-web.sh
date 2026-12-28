#!/bin/sh
# Build the pinned store service web fixture before running Chat's Hspec
# suite. Work in a copy because upstream rewrites public/index.html and
# public/sw.js. Keep only the assembled site in the disposable test tree.
set -eu
umask 077

[ "$#" -eq 1 ] || {
    echo "Usage: $0 CHAT_MAIN" >&2; exit 1
}
[ "$(uname -s)" = OpenBSD ] && [ "$(id -u)" -ne 0 ] || {
    echo 'Run as an unprivileged user on an authorized OpenBSD builder.' >&2
    exit 1
}
cd "$1/apps/simplex-store-service/web"
web=$(pwd -P)
for path in dist node_modules build; do
    if [ -e "$path" ] || [ -L "$path" ]; then
        echo "Expected a clean web test tree, found $path" >&2
        exit 1
    fi
done
[ -s package-lock.json ] && [ -s package.json ] || exit 1
case ${SIMPLEX_OFFLINE:-0} in
0) ;;
1) export npm_config_offline=true ;;
*)
    echo "Invalid SIMPLEX_OFFLINE" >&2; exit 1
    ;;
esac
# Keep the original depth for the suite's repository-relative artwork
# and recorded REST fixtures.
stage=$(mktemp -d "$web/../.web-test.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
trap 'exit 1' HUP INT TERM
cp -R package.json package-lock.json build.js check-tests.js tsconfig*.json public src test mock "$stage/"
cd "$stage"
node -e 'if (Number(process.versions.node.split(".")[0]) < 22) process.exit(1)'
node --version
npm --version
npm ci --include=dev --ignore-scripts --no-audit --no-fund
npm --ignore-scripts test
npm --ignore-scripts run build
[ -s dist/index.html ] && [ -s dist/sw.js ] && [ -d dist/assets ] || exit 1
mv dist "$web/dist"
cd "$web"
