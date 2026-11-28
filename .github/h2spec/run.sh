#!/bin/sh
set -eu

low=$1
h2spec=$2
port=${3:-18473}
work=$(mktemp -d)
trap 'kill "$server" 2>/dev/null || true; rm -rf "$work"' EXIT

"$low" build -c release "$(dirname "$0")/server.low" -o "$work/server"
"$work/server" "$port" &
server=$!

tries=0
until curl -s -o /dev/null "http://127.0.0.1:$port/"; do
    tries=$((tries + 1))
    if [ "$tries" -gt 50 ]; then
        echo "the server did not start on port $port" >&2
        exit 1
    fi
    sleep 0.1
done

"$h2spec" -h 127.0.0.1 -p "$port" -j "$work/report.xml" > "$work/report.txt" || true
tail -n 1 "$work/report.txt"

failed=$(awk '/<testcase/ { name = $0 } /<error>|<failure>/ { print name }' "$work/report.xml")
count=$(printf '%s\n' "$failed" | grep -c '<testcase' || true)
if [ "$count" -ne 1 ] || ! printf '%s\n' "$failed" | grep -q 'package="http2/3.5" classname="Sends invalid connection preface"'; then
    cat "$work/report.txt"
    echo "want one failure, http2/3.5 Sends invalid connection preface; got $count" >&2
    exit 1
fi
if ! grep -q '^146 tests, 145 passed, 0 skipped, 1 failed$' "$work/report.txt"; then
    echo "want 146 tests, 145 passed, 0 skipped, 1 failed" >&2
    exit 1
fi
