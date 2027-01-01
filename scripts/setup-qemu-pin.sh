#!/bin/sh
# Install a QEMU wrapper that pins each vCPU thread to a fixed runner CPU.
set -eu
case "${DIST_ARCH:-amd64}" in
amd64) ;;
arm64) exit 0 ;;
*)
    echo "Unsupported architecture for QEMU pinning: $DIST_ARCH" >&2
    exit 2
    ;;
esac
: "${RUNNER_TEMP:?Missing RUNNER_TEMP}"
: "${GITHUB_PATH:?Missing GITHUB_PATH}"
repo=$(pwd)
python=$(command -v python3) || {
    echo "python3 is not available" >&2
    exit 1
}
[ -f "$repo/scripts/qemu-cpu-pin.py" ] || {
    echo "Missing scripts/qemu-cpu-pin.py in $repo" >&2
    exit 1
}
dir="$RUNNER_TEMP/qemu-pinned"
mkdir -p "$dir"
cat >"$dir/qemu-system-x86_64" <<EOF
#!/bin/sh
exec "$python" "$repo/scripts/qemu-cpu-pin.py" /usr/bin/qemu-system-x86_64 "\$@"
EOF
chmod 755 "$dir/qemu-system-x86_64"
printf '%s\n' "$dir" >>"$GITHUB_PATH"
