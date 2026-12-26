#!/usr/bin/env bash
# Regression checks for crash attribution, verify divergence, retries and selection errors.
set -euo pipefail
repo=$PWD
runner=$repo/goose-test
mkdir -p .cache/goose
out=$PWD/$(mktemp -d .cache/goose/runner-review-XXXXXXXX)
trap 'rm -rf -- "$out"' EXIT
expect() {
    local label=$1 want=$2 rc=0
    shift 2
    "$@" >"$out/$label.log" 2>&1 || rc=$?
    if (( rc != want )); then
        cat "$out/$label.log" >&2
        echo "runner_review: $label: expected exit $want, got $rc" >&2
        exit 1
    fi
}
must_grep() {
    grep -Fq -- "$2" "$out/$1.log" || { cat "$out/$1.log" >&2; echo "runner_review: $1: missing [$2]" >&2; exit 1; }
}
must_grep_file() {
    grep -Fq -- "$3" "$2" || { cat "$2" >&2; echo "runner_review: $1: missing [$3] in $2" >&2; exit 1; }
}
must_not_grep() {
    if grep -Fq -- "$2" "$out/$1.log"; then cat "$out/$1.log" >&2; echo "runner_review: $1: unexpected [$2]" >&2; exit 1; fi
}

# H3: hard crashes in default isolation keep surviving tests and attribute CRASH.
mkdir -p "$out/crash/tests"
cat >"$out/crash/tests/crash.test.goose" <<'SUITE'
import testing;
import os;
fn pass(t: Test&) { t.check(true); }
fn exit0(t: Test&) { exit(0); }
fn exit3(t: Test&) { exit(3); }
SUITE
(
    cd "$out/crash"
    expect crash 1 "$runner" run tests/crash.test.goose --native --verbose --json "$out/crash.jsonl" --junit "$out/crash.xml"
    must_grep crash 'PASS tests/crash > pass'
    must_grep crash 'CRASH tests/crash > exit0 (exit 0'
    must_grep crash 'CRASH tests/crash > exit3 (exit 3'
    must_grep crash '1 passed, 2 failed, 0 skipped; 0 iterations; functions=3, assertions=1'
    must_grep crash 'selected=3, executed=3'
    must_grep_file crash "$out/crash.jsonl" '"type":"summary","backend":"native","suite":"tests/crash.test.goose","passed":1,"failed":2'
    must_grep_file crash "$out/crash.jsonl" '"selected":3,"executed":3'
    must_grep_file crash "$out/crash.jsonl" '"message":"CRASH (exit 0)"'
    must_grep_file crash "$out/crash.xml" '<testsuite tests="3" failures="2" skipped="0" pending="0" approved="0" functions="3" iterations="0" assertions="1"'
    if grep -Fq '"selected":0' "$out/crash.jsonl"; then echo 'runner_review: crash report lost selected count' >&2; exit 1; fi
    if grep -Eq '^Suite exited without completing:' "$out/crash.log"; then echo 'runner_review: crash leaked old unattributed message' >&2; exit 1; fi
)

# H2: verify runs both backends even when debug crashes, and reports divergence.
mkdir -p "$out/div/tests"
cat >"$out/div/tests/diverge.test.goose" <<'SUITE'
import testing;
fn ok(t: Test&) { let x = 9223372036854775807; t.check(x + 1 < 0); }
SUITE
(
    cd "$out/div"
    expect diverge 1 "$runner" verify tests/diverge.test.goose --json "$out/diverge.jsonl"
    must_grep diverge '[verify] DIVERGENCE: debug exit 1, native exit 0'
    must_grep diverge '[debug] CRASH tests/diverge > ok'
    must_grep diverge '[native] 1 passed, 0 failed'
    must_grep_file diverge "$out/diverge.jsonl" '"name":"tests/diverge > ok","backend":"debug","status":"fail"'
    must_grep_file diverge "$out/diverge.jsonl" '"name":"tests/diverge > ok","backend":"native","status":"pass"'
    must_grep_file diverge "$out/diverge.jsonl" '"type":"summary","backend":"native"'
)
mkdir -p "$out/vtimeout/tests"
cat >"$out/vtimeout/tests/spin.test.goose" <<'SUITE'
import testing;
fn spin(t: Test&) { while clock_ns() > 0 {} }
SUITE
(
    cd "$out/vtimeout"
    expect verify_timeout 124 "$runner" verify tests/spin.test.goose --timeout 1 --json "$out/vtimeout.jsonl"
    must_grep verify_timeout 'Suite timed out after 1s (tests/spin.test.goose, serial)'
    must_grep verify_timeout 'Suite timed out after 1s (tests/spin.test.goose, parallel)'
    must_grep_file verify_timeout "$out/vtimeout.jsonl" '"backend":"debug"'
    must_grep_file verify_timeout "$out/vtimeout.jsonl" '"backend":"native"'
)

# M5: retry count is exact, flaky passes are labelled in output and JSON, and
# retries=0 never retries.
mkdir -p "$out/flaky/tests"
cat >"$out/flaky/tests/flaky.test.goose" <<'SUITE'
import testing;
import process;
fn flaky(t: Test&) {
    t.command(["/bin/sh", "-c", "n=0; [ -f \"$FLAKY_COUNTER\" ] && n=$(cat \"$FLAKY_COUNTER\"); n=$((n+1)); echo \"$n\" > \"$FLAKY_COUNTER\"; [ \"$n\" -ge 2 ]"]);
    t.check(true);
}
SUITE
cat >"$out/flaky/tests/always.test.goose" <<'SUITE'
import testing;
import process;
fn always(t: Test&) {
    t.command(["/bin/sh", "-c", "n=0; [ -f \"$ALWAYS_COUNTER\" ] && n=$(cat \"$ALWAYS_COUNTER\"); n=$((n+1)); echo \"$n\" > \"$ALWAYS_COUNTER\"; exit 1"]);
    t.check(true);
}
SUITE
(
    cd "$out/flaky"
    expect flaky 0 env FLAKY_COUNTER="$out/flaky.count" "$runner" --retries 3 tests/flaky::flaky --verbose --json "$out/flaky.jsonl"
    must_grep flaky '[native] FLAKY passed after 1 retries'
    must_grep flaky 'flaky=1'
    test "$(cat "$out/flaky.count")" = 2
    must_grep_file flaky "$out/flaky.jsonl" '"flaky":true}'
    expect no_retry 1 env FLAKY_COUNTER="$out/noretry.count" "$runner" --retries 0 tests/flaky::flaky --quiet
    test "$(cat "$out/noretry.count")" = 1
    if grep -Fq 'FLAKY passed' "$out/no_retry.log"; then echo 'runner_review: retries=0 reported flaky' >&2; exit 1; fi
    expect attempts 1 env ALWAYS_COUNTER="$out/always.count" "$runner" --retries 2 tests/always::always --quiet
    test "$(cat "$out/always.count")" = 3
)

# M6: empty selection and missing rows are clean usage errors without generated paths.
cd "$repo"
expect no_filter 2 "$runner" run tests/guards.test.goose --native --filter tests/guards::nope
must_grep no_filter 'goose-test: no tests matched filter "tests/guards::nope" for tests/guards.test.goose'
must_not_grep no_filter 'main.goose'
expect no_list_filter 2 "$runner" list tests/guards.test.goose --filter tests/guards::nope
must_grep no_list_filter 'goose-test: no tests matched filter "tests/guards::nope" for tests/guards.test.goose'
must_not_grep no_list_filter 'main.goose'
expect no_rows_filter 2 "$runner" list tests/guards.test.goose --rows --filter tests/guards::nope
must_grep no_rows_filter 'goose-test: no tests matched filter "tests/guards::nope" for tests/guards.test.goose'
must_not_grep no_rows_filter 'main.goose'
expect no_rows_case 2 "$runner" list tests/guards.test.goose --rows --case 99
must_grep no_rows_case 'goose-test: no rows matched for tests/guards.test.goose'
must_not_grep no_rows_case 'main.goose'

# Exit 137 from a suite is reported as the documented timeout status with reports.
mkdir -p "$out/exit137/tests"
cat >"$out/exit137/tests/exit137.test.goose" <<'SUITE'
import testing;
import os;
fn exit_137(t: Test&) { exit(137); }
SUITE
(
    cd "$out/exit137"
    expect exit137 137 "$runner" run tests/exit137.test.goose --native --json "$out/exit137.jsonl" --junit "$out/exit137.xml"
    must_grep exit137 'Suite timed out after 300s (tests/exit137.test.goose, parallel)'
    must_grep_file exit137 "$out/exit137.jsonl" '"message":"suite timed out after 300s"'
    must_grep_file exit137 "$out/exit137.jsonl" '"type":"summary","backend":"native"'
    must_grep_file exit137 "$out/exit137.xml" '<testcase name="suite error" classname="native"><failure>suite timed out after 300s</failure></testcase>'
)

# JUnit output must be escaped and structurally well formed (without assuming
# xmllint or Python are installed).
mkdir -p "$out/junit/tests"
cat >"$out/junit/tests/xml.test.goose" <<'SUITE'
import testing;
fn fail(t: Test&) { t.check(false, "bad <&\" > \t"); }
fn skip(t: Test&) { t.omit(Omit.Skip, "why <&"); }
fn pass(t: Test&) { t.check(true); }
SUITE
(
    cd "$out/junit"
    expect junit 1 "$runner" run tests/xml.test.goose --native --permissive --allow-skipped --json "$out/junit.jsonl" --junit "$out/junit.xml"
    must_grep_file junit "$out/junit.xml" '<testsuite tests="3" failures="1" skipped="1"'
    must_grep_file junit "$out/junit.xml" 'bad &lt;&amp;&quot; &gt;'
    must_grep_file junit "$out/junit.xml" 'why &lt;&amp;'
    first=$(head -n1 "$out/junit.xml")
    last=$(tail -n1 "$out/junit.xml")
    [[ $first == '<testsuite '* ]] || { echo "runner_review: junit bad first line: $first" >&2; exit 1; }
    [[ $last == '</testsuite>' ]] || { echo "runner_review: junit bad last line: $last" >&2; exit 1; }
    test "$(grep -Fc '<testcase ' "$out/junit.xml")" = 3
    test "$(grep -Fc '</testcase>' "$out/junit.xml")" = 3
    test "$(grep -Fc '<failure>' "$out/junit.xml")" = 1
    test "$(grep -Fc '<skipped ' "$out/junit.xml")" = 1
    if LC_ALL=C grep -q $'\x1b' "$out/junit.xml"; then echo 'runner_review: raw ESC in JUnit' >&2; exit 1; fi
    if command -v xmllint >/dev/null; then xmllint --noout "$out/junit.xml"; fi
    # Crash-recovery JUnit is also closed and counts every selected function.
    must_grep_file crash "$out/crash.xml" '</testsuite>'
    test "$(tail -n1 "$out/crash.xml")" = '</testsuite>'
)

echo 'runner_review: all checks passed'
