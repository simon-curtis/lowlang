#!/bin/sh
set -eu

low=$1
tlsfuzzer=$2
python=$3
port=${4:-19443}
here=$(cd "$(dirname "$0")" && pwd)
want="83 runs, 89 scripts left out, 1182 conversations excepted, 0 failed"
work=$(mktemp -d)
trap 'kill "$server" 2>/dev/null || true; rm -rf "$work"' EXIT

"$low" build -c release "$here/server" -o "$work/server"
"$low" build -c release "$here/runner" -o "$work/runner"
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$work/rsa.pem" 2>/dev/null
"$work/server" "$port" "$work/rsa.pem" > "$work/server.txt" &
server=$!

tries=0
until [ "$(grep -c '^listening' "$work/server.txt")" -eq 4 ]; do
    tries=$((tries + 1))
    if [ "$tries" -gt 50 ] || ! kill -0 "$server" 2>/dev/null; then
        cat "$work/server.txt"
        echo "the server did not start on port $port" >&2
        exit 1
    fi
    sleep 0.1
done

"$work/runner" "$here/scripts.txt" "$python" "$here/modern.py" "$tlsfuzzer" "$port" > "$work/report.txt" || true
cat "$work/report.txt"
if [ "$(tail -n 1 "$work/report.txt")" != "$want" ]; then
    grep '^FAIL' "$work/report.txt" >&2 || true
    echo "want $want" >&2
    exit 1
fi
