#!/usr/bin/env bash
set -euo pipefail

readonly suites=(fixtures programs std)
readonly nightly_suites=(checked collect verify)
readonly program_jobs=4

fail() {
    printf 'test: %s\n' "$1" >&2
    exit 2
}

close_inherited_descriptors() {
    local descriptor
    for descriptor in $(command ls /proc/$$/fd); do
        if [ "$descriptor" -gt 2 ] && [ "$descriptor" -ne 255 ]; then
            eval "exec $descriptor>&-"
        fi
    done
}

run_fixtures() {
    "$low" build -c release compiler/lowtest -o "$work/lowtest" && "$work/lowtest" "$low" run fail lint test
}

report_program() {
    local name=$1 log=$work/programs/$1.log
    if [ "$(cat "$work/programs/$name.status")" != 0 ]; then
        cat "$log"
        printf '%stest: compiler/tests/%s failed\n' "${GITHUB_ACTIONS:+::error::}" "$name"
        return 1
    fi
    printf 'compiler/tests/%s: %s\n' "$name" "$(tail -n 1 "$log")"
}

run_programs() {
    local program status=0
    mkdir -p "$work/programs"
    printf '%s\n' compiler/tests/*/ | xargs -P "$program_jobs" -I{} sh -c 'name=$(basename "$1"); "$2" run "$1" > "$3/$name.log" 2>&1; echo $? > "$3/$name.status"' _ {} "$low" "$work/programs"
    for program in compiler/tests/*/; do
        report_program "$(basename "$program")" || status=1
    done
    return $status
}

run_every_program() {
    "$low" build -c release compiler/lowtest -o "$work/lowtest" && "$work/lowtest" "$low" "$1"
}

run_checked() {
    run_every_program checked
}

run_collect() {
    run_every_program collect
}

run_verify() {
    run_every_program verify
}

run_std() {
    "$low" test std/...
}

[ $# -ge 1 ] || fail "usage: ./test.sh <low binary> [${suites[*]} ${nightly_suites[*]}]..."
case $1 in
    /*) low=$1 ;;
    *) low=$PWD/$1 ;;
esac
shift
[ -x "$low" ] || fail "$low is not an executable"
[ $# -gt 0 ] || set -- "${suites[@]}"
for suite in "$@"; do
    [[ " ${suites[*]} ${nightly_suites[*]} " == *" $suite "* ]] || fail "$suite is not one of: ${suites[*]} ${nightly_suites[*]}"
done

cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trap 'exit 130' INT TERM
close_inherited_descriptors

failed=()
for suite in "$@"; do
    "run_$suite" || failed+=("$suite")
done
if [ ${#failed[@]} -gt 0 ]; then
    printf 'test: failed: %s\n' "${failed[*]}" >&2
    exit 1
fi
printf 'test: passed: %s\n' "$*"
