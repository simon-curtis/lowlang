#!/bin/sh
set -eu

low=$1
vectors=$2
want="359 files, 145424 vectors, 27832 passed, 117592 skipped, 0 failed"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

"$low" build -c release "$(dirname "$0")/runner" -o "$work/runner"
"$work/runner" "$vectors" > "$work/report.txt" || true
cat "$work/report.txt"
if [ "$(tail -n 1 "$work/report.txt")" != "$want" ]; then
    grep '^FAIL' "$work/report.txt" >&2 || true
    echo "want $want" >&2
    exit 1
fi
