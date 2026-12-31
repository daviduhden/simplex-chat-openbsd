#!/bin/sh
set -eu

# Validate a private GHC 9.14.2 and cabal-install 3.16.1.0 prefix with strict
# version checks, package database checks, OpenBSD executablePath behavior,
# and an offline cabal v2-build of a trivial package. All temporary build files
# stay under TOOLCHAIN_WORKDIR.

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=scripts/toolchain-common.sh
. "$script_dir/toolchain-common.sh"

toolchain_env
require_openbsd_user
# A failed revalidation must not leave a previous successful marker behind.
marker="$TOOLCHAIN_PREFIX/share/simplex-toolchain/validated.info"
marker_tmp="$marker.tmp.$$"
rm -f "$marker" "$marker_tmp"
cleanup_marker() {
    rm -f "$marker_tmp"
}
trap cleanup_marker EXIT
trap 'exit 1' HUP INT TERM
toolchain_target
clean_toolchain_env
for tool in cc install; do
    require_tool "$tool"
done
check_toolchain_tools

metadata="$TOOLCHAIN_PREFIX/share/simplex-toolchain/build-info.txt"
[ -f "$metadata" ] || die "Missing toolchain metadata: $metadata"
grep -qx "GHC: $GHC_VERSION" "$metadata" ||
    die "Toolchain metadata does not record GHC $GHC_VERSION"
grep -qx "cabal-install: $CABAL_VERSION" "$metadata" ||
    die "Toolchain metadata does not record cabal-install $CABAL_VERSION"
grep -qx "OpenBSD: $TOOLCHAIN_RELEASE $TOOLCHAIN_CHANNEL" "$metadata" ||
    die "Toolchain metadata does not match this OpenBSD target"
grep -qx "Architecture: $TOOLCHAIN_ARCH" "$metadata" ||
    die "Toolchain metadata does not match this architecture"

work="$TOOLCHAIN_WORKDIR/validate"
[ ! -e "$work" ] && [ ! -L "$work" ] || {
    case $work in
    "$TOOLCHAIN_WORKDIR"/validate) rm -rf "$work" ;;
    *) die "Refusing to remove unexpected validation path: $work" ;;
    esac
}
mkdir -p "$work/home" "$work/tmp" "$work/cabal" "$work/project"

PATH="$TOOLCHAIN_PREFIX/bin:$PATH"
HOME=$work/home
TMPDIR=$work/tmp
CABAL_DIR=$work/cabal
export PATH HOME TMPDIR CABAL_DIR
unset GHC_PACKAGE_PATH GHC_ENVIRONMENT GHC_TOP_DIR || true

[ "$(ghc --numeric-version)" = "$GHC_VERSION" ] ||
    die "Unexpected GHC version"
[ "$(cabal --numeric-version)" = "$CABAL_VERSION" ] ||
    die "Unexpected cabal-install version"
[ "$(ghc-pkg --version | awk '{print $NF}')" = "$GHC_VERSION" ] ||
    die "Unexpected ghc-pkg version"
libdir=$(ghc --print-libdir)
[ -d "$libdir" ] || die "Missing GHC libdir: $libdir"
libdir_real=$(cd -- "$libdir" && pwd -P)
prefix_real=$(cd -- "$TOOLCHAIN_PREFIX" && pwd -P)
case $libdir_real in
"$prefix_real"/*) ;;
*) die "Unexpected GHC libdir: $libdir" ;;
esac
[ -f "$libdir_real/settings" ] || die "Missing GHC settings under $libdir"
ghc-pkg check

cat >"$work/Hello.hs" <<'EOF'
module Main where

import System.Environment (executablePath)
import System.Exit (exitFailure)

main :: IO ()
main = do
  print (6 * 7 :: Int)
  case executablePath of
    Nothing -> do
      putStrLn "executablePath is not available"
      exitFailure
    Just query -> do
      result <- query
      case result of
        Nothing -> do
          putStrLn "executablePath returned Nothing"
          exitFailure
        Just path -> putStrLn ("executablePath=" <> path)
EOF
(
    cd "$work" || exit 1
    ghc -O0 -o "$work/hello" "$work/Hello.hs"
)
hello_output=$(cd "$work" && ./hello)
printf '%s\n' "$hello_output" | grep -Fqx '42'
printf '%s\n' "$hello_output" |
    grep -Fqx "executablePath=$work/hello"

cat >"$work/project/cabal.project" <<EOF
packages: .
EOF
cat >"$work/project/toolchain-smoke.cabal" <<EOF
cabal-version: 3.0
name: toolchain-smoke
version: 0.1.0.0
build-type: Simple

executable toolchain-smoke
  main-is: Main.hs
  hs-source-dirs: .
  c-sources: toolchain-smoke.c
  cc-options: -std=c23 -Wall -Wextra -Werror
  build-depends: base >= 4.22 && < 5
  default-language: GHC2024
EOF
cat >"$work/project/toolchain-smoke.c" <<'EOF'
#include <stddef.h>

int
toolchain_smoke_value(void)
{
	return 42;
}
EOF
cat >"$work/project/Main.hs" <<'EOF'
{-# LANGUAGE ForeignFunctionInterface #-}

module Main where

import Foreign.C.Types (CInt (..))
import System.Exit (exitFailure)

foreign import ccall unsafe "toolchain_smoke_value"
    cSmokeValue :: IO CInt

main :: IO ()
main = do
    value <- cSmokeValue
    if value == 42
        then putStrLn "cabal-smoke-ok"
        else exitFailure
EOF
(
    cd "$work/project"
    cabal --active-repositories=:none v2-build --offline \
        --disable-tests --disable-benchmarks
    smoke_bin=$(cabal --active-repositories=:none list-bin exe:toolchain-smoke)
    [ "$("$smoke_bin")" = cabal-smoke-ok ]
)

build_info_sha=$(file_sha256 "$metadata") ||
    die "Cannot hash toolchain metadata: $metadata"
runtime_sha=$(toolchain_runtime_digest "$TOOLCHAIN_PREFIX") ||
    die "Cannot digest toolchain runtime: $TOOLCHAIN_PREFIX"
[ -n "$build_info_sha" ] && [ -n "$runtime_sha" ] ||
    die "Empty toolchain digest"
{
    printf 'GHC: %s\n' "$GHC_VERSION"
    printf 'cabal-install: %s\n' "$CABAL_VERSION"
    printf 'Bootstrap GHC: %s\n' "$GHC_BOOTSTRAP_VERSION"
    printf 'OpenBSD: %s %s\n' "$TOOLCHAIN_RELEASE" "$TOOLCHAIN_CHANNEL"
    printf 'Architecture: %s\n' "$TOOLCHAIN_ARCH"
    printf 'Build-info SHA256: %s\n' "$build_info_sha"
    printf 'Toolchain runtime SHA256: %s\n' "$runtime_sha"
} >"$marker_tmp"
[ -s "$marker_tmp" ] || die "Failed to write validation marker"
mv "$marker_tmp" "$marker"
trap - EXIT HUP INT TERM

printf 'Validated GHC %s and cabal-install %s in %s\n' \
    "$GHC_VERSION" "$CABAL_VERSION" "$TOOLCHAIN_PREFIX"
