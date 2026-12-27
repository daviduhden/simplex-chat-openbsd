#!/bin/sh
set -eu

# Lightweight static validation that does not download sources or build
# software. External linters are used when installed; set STRICT_TOOLS=1 to
# require shellcheck and actionlint in addition to the base tools.

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
project=$(dirname "$script_dir")
cd "$project"

STRICT_TOOLS=${STRICT_TOOLS:-0}
missing=0

for tool in perl sh awk sed grep diff; do
    command -v "$tool" >/dev/null 2>&1 || {
        printf 'Missing required tool: %s\n' "$tool" >&2
        exit 1
    }
done

for file in scripts/*.pl scripts/*.pm tests/*.pl; do
    [ -f "$file" ] || continue
    perl -c "$file" >/dev/null
done

for file in scripts/*.sh; do
    sh -n "$file"
done

if command -v ksh >/dev/null 2>&1; then
    for file in scripts/*.ksh rc.d/*; do
        ksh -n "$file"
    done
else
    printf 'Skipping ksh syntax check (ksh not installed)\n'
    [ "$STRICT_TOOLS" -eq 0 ] || missing=1
fi

if command -v shellcheck >/dev/null 2>&1; then
    for file in scripts/*.sh; do
        shellcheck -x -s sh "$file"
    done
    for file in scripts/*.ksh rc.d/*; do
        shellcheck -x -s ksh "$file"
    done
else
    printf 'Skipping shellcheck (not installed)\n'
    [ "$STRICT_TOOLS" -eq 0 ] || missing=1
fi

if command -v actionlint >/dev/null 2>&1; then
    for file in .github/workflows/*.yml .github/workflows/*.yaml; do
        [ -f "$file" ] || continue
        actionlint "$file"
    done
else
    printf 'Skipping actionlint (not installed)\n'
    [ "$STRICT_TOOLS" -eq 0 ] || missing=1
fi

if command -v mandoc >/dev/null 2>&1; then
    mandoc -T lint -W warning man/*.1
else
    printf 'Skipping mandoc lint (mandoc not installed)\n'
    [ "$STRICT_TOOLS" -eq 0 ] || missing=1
fi

if command -v ruby >/dev/null 2>&1; then
    ruby -ryaml -rdate -e '
        files = Dir.glob(".github/**/*.{yml,yaml}", File::FNM_DOTMATCH).sort
        abort "No YAML files found under .github" if files.empty?
        files.each do |file|
            YAML.safe_load(
                File.read(file),
                permitted_classes: [Date, Time],
                aliases: true
            )
        end
    '
else
    printf 'Skipping YAML syntax validation (ruby not installed)\n'
    [ "$STRICT_TOOLS" -eq 0 ] || missing=1
fi

perl scripts/check-docs.pl
perl scripts/check-manifests.pl
perl tests/run-tests.pl

if [ -e .git ]; then
    if command -v git >/dev/null 2>&1; then
        git diff --check
        git diff --cached --check
    else
        printf 'Skipping git diff whitespace check (git not installed)\n'
        [ "$STRICT_TOOLS" -eq 0 ] || missing=1
    fi
fi

[ "$missing" -eq 0 ] || {
    printf 'Required static tools are missing (STRICT_TOOLS=1)\n' >&2
    exit 1
}

printf 'Static validation passed.\n'
