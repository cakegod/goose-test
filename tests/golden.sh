#!/usr/bin/env bash
# Golden outputs for text, JSON, JUnit, history and error messages. Run without
# arguments to compare; pass --update to rewrite the expected files from the
# current runner.
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
runner=$repo/goose-test
golden=$repo/tests/golden
repo_pattern=$(printf '%s' "$repo" | sed 's/[][\\.^$*+?(){}|#]/\\&/g')
mode=${1:-check}
[[ $mode == check || $mode == --update ]] || { echo 'usage: tests/golden.sh [--update]' >&2; exit 2; }
mkdir -p "$repo/.cache/goose"
out=$(mktemp -d "$repo/.cache/goose/golden-XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
failures=0
normalize_json() { sed -E 's/"ns":[0-9]+/"ns":0/g' "$1"; }
normalize_log() {
    sed -E -e '/^built \.cache\/goose\/test\.[A-Za-z0-9]+\/tests$/d' -e 's/: [0-9]+ ns$/: 0 ns/' -e "s#$repo_pattern/#REPO/#g" "$1"
}
check_file() {
    local name=$1 actual=$2
    local expected="$golden/expected/$name"
    if [[ $mode == --update ]]; then
        mkdir -p "$(dirname "$expected")"
        cp "$actual" "$expected"
        return 0
    fi
    if [[ ! -f $expected ]]; then
        echo "golden: missing expected file $name" >&2; failures=$((failures + 1)); return 0
    fi
    if ! cmp -s "$expected" "$actual"; then
        echo "golden: mismatch $name" >&2
        diff -u "$expected" "$actual" | head -80 >&2 || true
        failures=$((failures + 1))
    fi
}
project() {
    local dir=$1
    rm -rf -- "$dir"
    mkdir -p "$dir/tests"
    cp "$golden/fixtures/mixed.test.goose.fixture" "$dir/tests/mixed.test.goose"
    cp "$golden/fixtures/verify.test.goose.fixture" "$dir/tests/verify.test.goose"
    cp "$golden/fixtures/crash.test.goose.fixture" "$dir/tests/crash.test.goose"
    cp "$golden/fixtures/old.test.goose.fixture" "$dir/tests/old.test.goose"
    cp "$golden/fixtures/helper.test.goose.fixture" "$dir/tests/helper.test.goose"
    : >"$dir/goose-test.conf"
}
run_scenario() {
    local name=$1 dir=$2 directory=$3 expected_rc=$4
    shift 4
    local rc=0
    (cd "$directory" && "$runner" "$@") >"$out/$name.log" 2>&1 || rc=$?
    if (( rc != expected_rc )); then
        echo "golden: $name exit $rc expected $expected_rc" >&2
        cat "$out/$name.log" >&2
        failures=$((failures + 1))
    fi
    normalize_log "$out/$name.log" >"$out/$name.norm.log"
    check_file "$name.log" "$out/$name.norm.log"
}

# List and a mixed run with text, JSON, JUnit, history and failure replay.
p=$out/p1
project "$p"
run_scenario list_mixed p1 "$p" 0 list tests/mixed.test.goose
run_scenario run_mixed p1 "$p" 1 run tests/mixed.test.goose --native --permissive --allow-skipped --json "$out/mixed.jsonl" --junit "$out/mixed.xml"
normalize_json "$out/mixed.jsonl" >"$out/mixed.norm.jsonl"
check_file run_mixed.jsonl "$out/mixed.norm.jsonl"
check_file run_mixed.xml "$out/mixed.xml"
check_file run_mixed.history "$p/.cache/goose/history/tests/mixed.test.goose.failed"
run_scenario run_failed p1 "$p" 1 run tests/mixed.test.goose --native --failed --permissive --allow-skipped --json "$out/failed.jsonl" --junit "$out/failed.xml"
normalize_json "$out/failed.jsonl" >"$out/failed.norm.jsonl"
check_file run_failed.jsonl "$out/failed.norm.jsonl"
check_file run_failed.xml "$out/failed.xml"
check_file run_failed.history "$p/.cache/goose/history/tests/mixed.test.goose.failed"
run_scenario run_row_filter p1 "$p" 1 run tests/mixed.test.goose --native --filter 'tests/mixed::mixed[fail_row]' --json "$out/row.jsonl" --junit "$out/row.xml"
normalize_json "$out/row.jsonl" >"$out/row.norm.jsonl"
check_file run_row_filter.jsonl "$out/row.norm.jsonl"
check_file run_row_filter.xml "$out/row.xml"

# Verify text and reports, skipped-only exit 4, crash recovery and errors.
p=$out/p2
project "$p"
run_scenario verify_plain p2 "$p" 0 verify tests/verify.test.goose --permissive --verbose --json "$out/verify.jsonl" --junit "$out/verify.xml"
normalize_json "$out/verify.jsonl" >"$out/verify.norm.jsonl"
check_file verify_plain.jsonl "$out/verify.norm.jsonl"
check_file verify_plain.xml "$out/verify.xml"
run_scenario skip_all p2 "$p" 4 run tests/verify.test.goose --native --filter tests/verify::skipped --permissive --quiet --json "$out/skip.jsonl" --junit "$out/skip.xml"
normalize_json "$out/skip.jsonl" >"$out/skip.norm.jsonl"
check_file skip_all.jsonl "$out/skip.norm.jsonl"
check_file skip_all.xml "$out/skip.xml"
run_scenario crash p2 "$p" 1 run tests/crash.test.goose --native --verbose --json "$out/crash.jsonl" --junit "$out/crash.xml"
normalize_json "$out/crash.jsonl" >"$out/crash.norm.jsonl"
check_file crash.jsonl "$out/crash.norm.jsonl"
check_file crash.xml "$out/crash.xml"
run_scenario old_syntax p2 "$p" 3 list tests/old.test.goose
run_scenario helper_error p2 "$p" 3 list tests/helper.test.goose

if (( failures > 0 )); then
    echo "golden: $failures check(s) failed" >&2
    exit 1
fi
echo 'golden: all checks passed'
