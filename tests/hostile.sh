#!/usr/bin/env bash
set -euo pipefail
out=$(mktemp -d .cache/goose/hostile-XXXXXXXX)
trap 'rm -rf "$out"' EXIT
reject() {
    local rc=0
    ./goose-test "$@" >"$out/log" 2>&1 || rc=$?
    if (( rc == 0 )); then echo "unexpected success: $*"; exit 1; fi
}
for backend in --debug --native; do
    reject run tests/hostile.goose "$backend" --filter test_exit
    grep -q 'without completing' "$out/log"
    reject run tests/hostile.goose "$backend" --filter test_spin --timeout 1
    grep -q 'timed out' "$out/log"
    reject run tests/hostile.goose "$backend" --filter test_bytes --json "$out/data" --junit "$out/xml"
    for f in data xml; do
        iconv -f UTF-8 -t UTF-8 "$out/$f" >/dev/null
        grep -Fq 'xff' "$out/$f"
    done
    ./goose-test run tests/hostile.goose "$backend" --filter test_healthy
    grep -qx "hostile::test_bytes ${backend#--}" .cache/goose/history/tests/hostile.goose.failed
    reject run tests/hostile.goose "$backend" --filter test_is_empty
    grep -q 'no assertions' "$out/log"
done
for backend in --debug --native; do
    reject run tests/rows.goose "$backend" --jobs 2 --json "$out/rows" --junit "$out/suite"
    grep -q '2 passed, 4 failed' "$out/log"
    test "$(wc -l <"$out/rows")" = 7
    grep -q 'tests="6" failures="4"' "$out/suite"
    ./goose-test run tests/rows.goose "$backend" --filter 'matrix[middle]' --quiet
    ./goose-test run tests/rows.goose "$backend" --filter 'indices[1]' --quiet
    reject run tests/rows.goose "$backend" --failed
    grep -q '0 passed, 4 failed' "$out/log"
    reject run tests/rows.goose "$backend" --filter 'matrix[absent]'
    grep -q 'no matching case' "$out/log"
    reject run tests/rows.goose "$backend" --fail-fast
    grep -q '0 passed, 1 failed' "$out/log"
done
{
    echo 'import testing from "../../../testing";'
    for i in $(seq 1 130); do echo "fn test_$i(t: Test&) { t.check(true); }"; done
} >"$out/many.goose"
./goose-test run "$out/many.goose" --native --fail-fast --quiet | grep -q '130 passed, 0 failed'
./goose-test verify examples/helpers.goose --strict --jobs 2
reject run tests/hostile.goose --filter test_binary
grep -q "first difference at byte 4 .*line 2, byte column 3" "$out/log"
grep -q 'expected: bb' "$out/log"
grep -q 'actual:   ff' "$out/log"
reject run tests/hostile.goose --filter count
grep -q 'expected 2 assertions, got 1' "$out/log"
grep -q 'expected 2 cases, got 1' "$out/log"
reject run tests/hostile.goose --filter json
grep -q '0 passed, 2 failed' "$out/log"
reject run tests/hostile.goose --filter context
grep -q 'shrunk to 1 bytes: !' "$out/log"
grep -q 'input = 42' "$out/log"
cat >"$out/duplicates.goose" <<'SUITE'
import testing from "../../../testing";
fn test_duplicate(t: Test&) {}
fn test_duplicate(t: Test&) {}
SUITE
reject list "$out/duplicates.goose"
grep -q 'duplicate test: test_duplicate' "$out/log"
for jobs in 1 3; do
    reject run tests/review.goose --jobs "$jobs" --allow-skipped --verbose --json "$out/events" --junit "$out/suite"
    grep -q '5 passed, 4 failed, 1 skipped' "$out/log"
    grep -q 'tests="10" failures="4" skipped="1"' "$out/suite"
    grep -q 'test_double\[same#2\]' "$out/log"
    grep -q 'PASS review::test_later' "$out/log"
    test "$(wc -l <"$out/events")" = 11
    if command -v jq >/dev/null; then jq -es 'length==11' "$out/events" >/dev/null; fi
    if command -v xmllint >/dev/null; then xmllint --noout "$out/suite"
    elif command -v python3 >/dev/null; then python3 -c 'import sys, xml.etree.ElementTree as ET; ET.parse(sys.argv[1])' "$out/suite"
    else echo 'SKIP XML validation requires xmllint or python3' >&2; fi
done
./goose-test run tests/review.goose --filter double --case 0 --quiet
./goose-test run tests/review.goose --filter 'double[same#2]' --quiet
reject run tests/review.goose --filter 'double[same]' --case 0
grep -q 'Choose either' "$out/log"
reject run tests/review.goose --json "$out/same" --junit "$out/same"
grep -q 'distinct report' "$out/log"
mkdir -p "$out/reports"
reject run examples/basic.goose --json "$out/reports/../same-report" --junit "$out/same-report"
grep -q 'distinct report' "$out/log"
reject run examples/basic.goose --case a1
grep -q 'Invalid value for --case' "$out/log"
reject run examples/basic.goose --case -1
grep -q 'Invalid value for --case' "$out/log"
reject run examples/basic.goose --json
grep -q 'Missing value for --json' "$out/log"
export GT_MARKER=$PWD/$out/late
reject run tests/deadline.goose --timeout 1
grep -q 'timed out' "$out/log"
sleep 0.6
test ! -e "$GT_MARKER"
for backend in --debug --native; do
    reject run tests/guards.goose "$backend" --strict
    grep -q '4 failed' "$out/log"
    ./goose-test run tests/guards.goose "$backend" --filter property --case 0
    reject run tests/guards.goose "$backend" --failed --filter property
    grep -q -- '--case 1' "$out/log"
    reject run tests/callbacks.goose "$backend" --allow-skipped
    grep -q '1 passed, 5 failed, 1 skipped' "$out/log"
    grep -q 'incomplete callback' "$out/log"
    grep -Fqx "callbacks::test_generated_return[seed=1,case=1] ${backend#--}" .cache/goose/history/tests/callbacks.goose.failed
    reject run tests/callbacks.goose "$backend" --allow-skipped --failed --filter generated_return
    grep -q 'callbacks::test_generated_return\[seed=1,case=1\]' "$out/log"
    ./goose-test run tests/callbacks.goose "$backend" --filter legit_pass --strict
    reject run tests/callbacks.goose "$backend" --allow-skipped --filter legit_fail
    grep -q '0 passed, 1 failed, 1 skipped' "$out/log"
    reject run tests/json_compare.goose "$backend" --strict
    grep -q '3 passed, 11 failed' "$out/log"
    grep -q 'invalid JSON' "$out/log"
    for name in reordered escaped large_equal; do
        ./goose-test run tests/json_compare.goose "$backend" --filter "$name" --strict --quiet
    done
    history=.cache/goose/history/tests/property_history.goose.failed
    rm -f "$history"
    reject run tests/property_history.goose "$backend" --seed 1
    grep -q 'property_history::test_property\[seed=1,case=1\]' "$out/log"
    grep -Fqx "property_history::test_property[seed=1,case=1] ${backend#--}" "$history"
    reject run tests/property_history.goose "$backend" --seed 2
    grep -Fqx "property_history::test_property[seed=2,case=2] ${backend#--}" "$history"
    ./goose-test run tests/property_history.goose "$backend" --seed 1 --case 0
    grep -Fqx "property_history::test_property[seed=1,case=1] ${backend#--}" "$history"
    grep -Fqx "property_history::test_property[seed=2,case=2] ${backend#--}" "$history"
    GT_PROPERTY_FIX=1 ./goose-test run tests/property_history.goose "$backend" --seed 1
    ! grep -q 'seed=1' "$history"
    grep -Fqx "property_history::test_property[seed=2,case=2] ${backend#--}" "$history"
    reject run tests/property_history.goose "$backend" --failed --filter property
    grep -q -- '--seed 2 --case 2' "$out/log"
    GT_PROPERTY_FIX=2 ./goose-test run tests/property_history.goose "$backend" --seed 2 --case 2
    ! grep -q 'seed=2' "$history"
    reject run tests/property_history.goose "$backend" --seed 1
    reject run tests/property_history.goose "$backend" --seed 2
    GT_PROPERTY_FIX=12 ./goose-test run tests/property_history.goose "$backend" --failed --filter property
    ! grep -q 'test_property' "$history"
    reject run tests/property_history.goose "$backend" --seed 2 --strict
    grep -Fqx "property_history::test_property[seed=2,case=2] ${backend#--}" "$history"
    GT_PROPERTY_SMALL=1 ./goose-test run tests/property_history.goose "$backend" --seed 2 --strict --quiet
    grep -Fqx "property_history::test_property[seed=2,case=2] ${backend#--}" "$history"
    GT_PROPERTY_SMALL=1 reject run tests/property_history.goose "$backend" --failed --strict --quiet
    grep -q 'stale selection' "$out/log"
    grep -Fqx "property_history::test_property[seed=2,case=2] ${backend#--}" "$history"
    rm -f "$history"
done
cat >"$out/verify_fail.goose" <<'SUITE'
import testing from "../../../testing";
fn test_fail(t: Test&) { t.check(false); }
SUITE
reject verify "$out/verify_fail.goose" --strict --quiet
[[ $(grep -c 'passed, ' "$out/log") == 2 ]] || { echo "verify did not run both backends" >&2; exit 1; }
cat >"$out/verify_compile.goose" <<'SUITE'
import testing from "../../../testing";
fn test_ok(t: Test&) { t.check(true); }
SUITE
./goose-test verify "$out/verify_compile.goose" --quiet
cat >"$out/verify_compile.goose" <<'SUITE'
import testing from "../../../testing";
fn test_ok(t: Test&) { t.check(true); }
fn test_ok(t: Test&) { t.check(true); }
SUITE
reject verify "$out/verify_compile.goose" --quiet
[[ $(grep -c 'duplicate test: test_ok' "$out/log") == 1 ]] || { echo "verify repeated setup failure" >&2; exit 1; }
! grep -q 'No such file or directory' "$out/log"
cat >"$out/sparse.goose" <<'SUITE'
import testing from "../../../testing";
fn test_sparse(t: Test&) { t.generated(3) { i, _ => if i == 0 { t.check(true); } }; }
SUITE
for backend in --debug --native; do
    reject run "$out/sparse.goose" "$backend" --strict
    grep -q 'no assertions' "$out/log"
done
cat >"$out/json.goose" <<'SUITE'
import testing from "../../../testing";
fn test_reserved(t: Test&) { t.check(true); }
SUITE
reject check "$out/json.goose"
grep -q 'suite module name conflicts' "$out/log"
for backend in --debug --native; do
    reject run tests/feedback/contracts.goose "$backend" --strict
    grep -Fq 'FAIL contracts::test_wrapped[one]' "$out/log"
    grep -Fq 'case = 1' "$out/log"
    grep -Fq 'FAIL contracts::test_bare: incomplete callback' "$out/log"
    grep -Fq 'FAIL contracts::test_setup_only: no assertions' "$out/log"
    grep -Fq '2 passed, 4 failed' "$out/log"
    reject run tests/feedback/contracts.goose "$backend" --strict --filter 'test_duplicate_property[seed=1,case=1]'
    grep -Fq 'use one generated property per test function' "$out/log"
    grep -Fq '1 iterations' "$out/log"
done

# stdout contains only JSONL, including when tests print other text.
rc=0
./goose-test verify tests/feedback/evidence.goose --json - >"$out/events" 2>"$out/human" || rc=$?
test "$rc" = 1
test "$(wc -l <"$out/events")" = 12
grep -Fq 'JSON differs at $["items"][1]["id"]: expected 19, got 17' "$out/human"
grep -Fq 'JSON differs at $["a"][0]: expected 0, got <missing>' "$out/human"
grep -Fq 'JSON differs at $["a"]: expected <missing>, got false' "$out/human"
grep -Fq 'JSON depth exceeds 256' "$out/human"
if command -v jq >/dev/null; then
    jq -es '
        ([.[] | select(.offset==32768 and .check=="equal" and (.message|length)<300
          and .file=="tests/feedback/evidence.goose" and .line>0 and .actual=="31"
          and .expected=="32" and .replay[5]=="evidence::test_output[late%20difference]") | .backend] == ["debug","native"])
        and ([.[] | select(.path=="$[\"items\"][1][\"id\"]" and .actual=="17" and .expected=="19")] | length==2)
        and ([.[] | select(.scope=="suite" and .executed==5 and .stale==0 and .selected==5)] | length==2)' "$out/events" >/dev/null
    mapfile -t replay < <(jq -r 'select(.offset==32768 and .backend=="native") | .replay[1:][]' "$out/events")
    reject "${replay[@]}"
    grep -Fq 'first difference at byte 32768' "$out/log"
    grep -Fq 'scope=filtered, selected=1, executed=1, stale=0' "$out/log"
fi
