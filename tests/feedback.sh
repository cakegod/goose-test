#!/usr/bin/env bash
# Framework regression tests named by migration feedback point.
# Each block fails before its fix.
set -uo pipefail
mkdir -p .cache/goose
out=$(mktemp -d .cache/goose/feedback-XXXXXXXX)
cleanup() {
    rm -rf "$out" .cache/goose/feedback-snapshot
    rm -f .cache/goose/history/tests/feedback/*.test.goose.failed .cache/goose/history/tests/feedback/*.test.goose.approved
}
trap cleanup EXIT
failures=0
fail() { printf 'FEEDBACK FAIL: %s\n' "$*" >&2; failures=$((failures + 1)); }

run_status() {
    local label=$1 expected=$2; shift 2
    local log="$out/$label.log" rc=0
    "$@" >"$log" 2>&1 || rc=$?
    if (( rc != expected )); then
        fail "$label: exit $rc, expected $expected"
        tail -20 "$log" >&2
        return 1
    fi
    return 0
}
must_grep() {
    local label=$1 pattern=$2
    if ! grep -Fq -- "$pattern" "$out/$label.log"; then
        fail "$label: missing [$pattern]"
        tail -20 "$out/$label.log" >&2
    fi
}
must_not_grep() {
    local label=$1 pattern=$2
    if grep -Fq -- "$pattern" "$out/$label.log"; then
        fail "$label: unexpected [$pattern]"
    fi
}
must_grep_count() {
    local label=$1 pattern=$2 expected=$3 count
    count=$(grep -Fc -- "$pattern" "$out/$label.log" || true)
    if [[ $count != "$expected" ]]; then fail "$label: [$pattern] count $count, expected $expected"; fi
}
file_count() {
    local what=$1 file=$2 pattern=$3 expected=$4 count
    count=$(grep -Fc -- "$pattern" "$file" || true)
    if [[ $count != "$expected" ]]; then fail "$what: $file [$pattern] count $count, expected $expected"; fi
}
must_line_count() {
    local label=$1 file=$2 expected=$3 count
    count=$(wc -l <"$file" | tr -d ' ')
    if [[ $count != "$expected" ]]; then fail "$label: $file has $count lines, expected $expected"; fi
}
must_log_lines() {
    local label=$1 expected=$2 count
    count=$(grep -vc '^built ' "$out/$label.log" || true)
    if [[ $count != "$expected" ]]; then fail "$label: $count output lines, expected $expected"; fi
}
must_file_grep() {
    local file=$1 pattern=$2
    if ! grep -Fq -- "$pattern" "$file"; then fail "docs: $file missing [$pattern]"; fi
}

# B1: suite basename collides with an imported package/module.
run_status B1_collision 0 ./goose-test run tests/collision.test.goose --native --jobs 2 --quiet
must_grep B1_collision '1 passed, 0 failed, 0 skipped; 0 iterations'
run_status B1_package 0 ./goose-test run tests/feedback/process.test.goose --native --quiet
must_grep B1_package '1 passed, 0 failed, 0 skipped; 0 iterations'

# B2, B3, B4: private same_json, ProcessOptions/Command and fixture/put
# must not collide with project helpers in imported packages.
run_status B2_B3_B4_imports 0 ./goose-test run tests/feedback/imports.test.goose --native --quiet
must_grep B2_B3_B4_imports '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=5'

# M1: suite argv after -- reach t.raw_args() on both backends,
# and the runner passes the trailing count, not a fixed argv layout.
run_status M1_args 0 ./goose-test verify tests/feedback/args.test.goose --jobs 2 --verbose -- alpha 'beta gamma'
must_grep M1_args '[debug] 1 passed, 0 failed, 0 skipped'
must_grep M1_args '[native] 1 passed, 0 failed, 0 skipped'
run_status M1_args_empty 0 ./goose-test verify tests/feedback/args_empty.test.goose --jobs 2 --verbose
must_grep M1_args_empty '[debug] 1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=1'
must_grep M1_args_empty '[native] 1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=1'

# M2: t.check(false, reason) records one assertion and --strict accepts a fail-only test.
run_status M2_failcount 1 ./goose-test run tests/feedback/failcount.test.goose --debug --strict --quiet
must_grep M2_failcount 'FAIL tests/feedback/failcount > fail only: tests/feedback/failcount.test.goose:5: failure: explicit failure'
must_grep M2_failcount 'assertions=1'
must_not_grep M2_failcount 'no assertions'

# M3: assertion failures include test, file, line, expected, actual and reason.
M3_cases=(
  'is_true|messages.test.goose:3:|expected true, got false|[reason one]|'
  'prefix|messages.test.goose:4:|comparison failed: actual item, expected gem|[prefix reason]|'
  'row|messages.test.goose:5:|row '\''has space'\'': expected 2, got 1|[eq reason]|tests/feedback/messages > row > has space'
  'approx_equal|messages.test.goose:6:|expected 2.0 +/- 0.1, got 1.0|[tol reason]|'
  'contains|messages.test.goose:7:|comparison failed: actual abc, expected zz|[needle reason]|'
)
for entry in "${M3_cases[@]}"; do
    IFS='|' read -r name p1 p2 p3 p4 <<<"$entry"
    run_status "M3_$name" 1 ./goose-test run tests/feedback/messages.test.goose --debug --filter "tests/feedback/messages::$name" --quiet
    must_grep "M3_$name" "FAIL tests/feedback/messages > ${name//_/ }"
    must_grep "M3_$name" "$p1"
    must_grep "M3_$name" "$p2"
    must_grep "M3_$name" "$p3"
    if [[ -n $p4 ]]; then must_grep "M3_$name" "$p4"; fi
done

# M4, M5, m3: typed assertions, fixture helpers in testing and arbitrary links.
run_status M4_M5_assertions 0 ./goose-test run tests/feedback/assertions.test.goose --native --quiet
must_grep M4_M5_assertions '2 passed, 0 failed, 0 skipped; 0 iterations; functions=2, assertions=19'
run_status M4_M5_fixtures 0 ./goose-test run tests/feedback/fixtures.test.goose --native --quiet
must_grep M4_M5_fixtures '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=12'
run_status M4_m3_contains_fail 1 ./goose-test run tests/feedback/assertions_fail.test.goose --debug --filter tests/feedback/assertions_fail::contains_item --quiet
must_grep M4_m3_contains_fail 'assertions_fail.test.goose:3: failure: comparison failed: actual [1, 2], expected 3 [item reason]'
run_status M4_m3_same_items_fail 1 ./goose-test run tests/feedback/assertions_fail.test.goose --debug --filter tests/feedback/assertions_fail::items_equal --quiet
must_grep M4_m3_same_items_fail 'assertions_fail.test.goose:4: failure: item 1 differs: expected 3, got 2 [items reason]'
run_status M4_m3_less_fail 1 ./goose-test run tests/feedback/assertions_fail.test.goose --debug --filter tests/feedback/assertions_fail::less_than --quiet
must_grep M4_m3_less_fail 'assertions_fail.test.goose:5: failure: comparison failed: actual 3, expected 2 [less reason]'
run_status m3_same_file_fail 1 ./goose-test run tests/feedback/assertions_fail.test.goose --debug --filter tests/feedback/assertions_fail::file_id_equal --quiet
must_grep m3_same_file_fail 'assertions_fail.test.goose:10: failure: expected same file: '
must_grep m3_same_file_fail 'have different device/inode [identity reason]'

# M6: environment overlays ambient env; clear_environment replaces it.
run_status M6_env 0 env APP_BASE=kept ./goose-test verify tests/feedback/env.test.goose --jobs 2 --verbose
must_grep M6_env '[debug] 6 passed, 0 failed, 0 skipped'
must_grep M6_env '[native] 6 passed, 0 failed, 0 skipped'
run_status sandbox_options 0 ./goose-test run tests/feedback/sandbox.test.goose --native --quiet
must_grep sandbox_options '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=9'
run_status range_edges 0 ./goose-test run tests/feedback/range_edges.test.goose --native --quiet
must_grep range_edges '11 passed, 0 failed, 0 skipped; 20 iterations; functions=5, assertions=20'
must_not_grep range_edges 'division by zero'
run_status entries_newline 0 ./goose-test run tests/feedback/entries.test.goose --native --quiet
must_grep entries_newline '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=2'

# M7: t.expect failures show argv, cwd, env mode, stdout/stderr, bounded tail
# with explicit omitted-byte marker, and preserved scratch with --keep-failed.
run_status M7_diag 1 ./goose-test run tests/feedback/diagnostics.test.goose --debug --filter tests/feedback/diagnostics::diag --quiet --keep-failed
must_grep M7_diag 'FAIL tests/feedback/diagnostics > diag: tests/feedback/diagnostics.test.goose:6: failure: expected exit 0, got 3'
must_grep M7_diag "argv: /bin/sh -c 'printf out; printf err >&2; exit 3'"
must_grep M7_diag 'cwd: /tmp'
must_grep M7_diag "env: inherit+overlay [GT_FLAG]"
must_not_grep M7_diag 'GT_FLAG=1'
must_grep M7_diag 'stdout (3 bytes): out'
must_grep M7_diag 'stderr (3 bytes): err'
must_grep M7_diag 'preserved scratch: '
preserved=$(sed -n 's/^Preserved fixtures: //p' "$out/M7_diag.log" | head -1)
if [[ -n $preserved && -d $preserved ]]; then rm -rf "$preserved"; else fail "M7_diag: preserved scratch missing: $preserved"; fi
run_status M7_long 1 ./goose-test run tests/feedback/diagnostics.test.goose --debug --filter tests/feedback/diagnostics::long --quiet
must_grep M7_long 'expected exit 0, got 5'
must_grep M7_long 'stdout (3000 bytes): '
must_grep M7_long '[1464 bytes omitted]'
must_grep M7_long 'stderr (0 bytes): '
if (( $(wc -c <"$out/M7_long.log") > 6000 )); then fail "M7_long: output was not bounded"; fi

# M8, m1: labels with spaces, unique labels, multiple tables, list --rows,
# JSON display names and raw full-path [name] selection.
run_status M8_labels 0 ./goose-test run tests/feedback/labels.test.goose --native --quiet --json "$out/labels.jsonl"
must_grep M8_labels '7 passed, 0 failed, 0 skipped; 7 iterations; functions=1, assertions=7'
grep -Fq '"name":"tests/feedback/labels > labels > Ice Nova"' "$out/labels.jsonl" || fail 'M8 JSON: missing Ice Nova display name'
grep -Fq '"name":"tests/feedback/labels > labels > dup again"' "$out/labels.jsonl" || fail 'M8 JSON: missing underscore display name'
must_line_count M8_json "$out/labels.jsonl" 8
run_status M8_list 0 ./goose-test list tests/feedback/labels.test.goose
must_grep M8_list 'tests/feedback/labels::labels'
must_line_count M8_list "$out/M8_list.log" 1
run_status M8_rows 0 ./goose-test list tests/feedback/labels.test.goose --rows
must_grep M8_rows 'tests/feedback/labels::labels[Ice Nova]'
must_grep M8_rows 'tests/feedback/labels::labels[dup_again]'
must_grep M8_rows 'tests/feedback/labels::labels[3]'
must_log_lines M8_rows 7
for filter in 'Ice Nova' 'dup_again'; do
    label="M8_filter_${filter// /_}"
    run_status "$label" 0 ./goose-test run tests/feedback/labels.test.goose --native --quiet --filter "tests/feedback/labels::labels[$filter]"
    must_grep "$label" '1 passed, 0 failed, 0 skipped; 1 iterations'
done
run_status M8_filter_display 2 ./goose-test run tests/feedback/labels.test.goose --native --quiet --filter 'tests/feedback/labels::labels[=Ice Nova]'
must_grep M8_filter_display 'use [name] instead of [=display]'
run_status M8_filter_dup 0 ./goose-test run tests/feedback/labels.test.goose --native --quiet --filter 'tests/feedback/labels::labels[dup]'
must_grep M8_filter_dup '1 passed, 0 failed, 0 skipped; 1 iterations'
run_status property_id 1 ./goose-test run tests/guards.test.goose --debug --filter 'tests/guards::property[seed=12,case=1]'
must_grep property_id 'FAIL tests/guards > property > seed=12,case=1: tests/guards.test.goose:4: --seed 12 --case 1: expected true, got false'
run_status mixed_rows 0 ./goose-test list tests/feedback/identity.test.goose --rows
for id in 0 same_one same_two more; do
    must_grep_count mixed_rows "tests/feedback/identity::mixed[$id]" 1
    run_status exact 0 ./goose-test run tests/feedback/identity.test.goose --debug --filter "tests/feedback/identity::mixed[$id]"
    must_grep exact '1 passed, 0 failed'
done
run_status display 2 ./goose-test verify tests/feedback/identity.test.goose --filter 'tests/feedback/identity::mixed[=same]' --verbose
must_grep display 'use [name] instead of [=display]'
run_status M8_filter_dup2 0 ./goose-test run tests/feedback/labels.test.goose --native --quiet --filter 'tests/feedback/labels::labels[dup_again]'
must_grep M8_filter_dup2 '1 passed, 0 failed, 0 skipped; 1 iterations'
run_status M8_filter_numeric 0 ./goose-test run tests/feedback/labels.test.goose --native --quiet --filter 'tests/feedback/labels::labels[3]'
must_grep M8_filter_numeric '1 passed, 0 failed, 0 skipped; 1 iterations'
run_status M8_labels_fail 1 ./goose-test run tests/feedback/labels_fail.test.goose --debug --json "$out/labels_fail.jsonl"
must_grep M8_labels_fail 'FAIL tests/feedback/labels fail > space > Ice Nova: tests/feedback/labels_fail.test.goose:2:'
must_grep M8_labels_fail "row 'Ice Nova': space row"
grep -Fq '"name":"tests/feedback/labels fail > space > Ice Nova"' "$out/labels_fail.jsonl" || fail 'M8 fail JSON: missing display name'
grep -Fq '"tests/feedback/labels_fail::space[Ice Nova]"' "$out/labels_fail.jsonl" || fail 'M8 fail JSON: missing raw replay selector'

# Redesign API: duplicate t.it labels fail and old row forms name replacements.
mkdir -p "$out/redesign_proj"
: > "$out/redesign_proj/goose-test.conf"
cat >"$out/redesign_proj/dup_label.test.goose" <<'GOOSE'
fn dup(t: Test&) { t.it("same") { t.check(true); }; t.it("same") { t.check(true); }; }
GOOSE
run_status redesign_dup 1 bash -c 'cd "$1" && exec "$2" run dup_label.test.goose --native --quiet' _ "$out/redesign_proj" "$PWD/goose-test"
must_grep redesign_dup 'duplicate it name: same'
printf 'fn old(t: Test&) { t.named("a") { t.check(true); }; }\n' > "$out/redesign_proj/old.test.goose"
run_status redesign_named 3 bash -c 'cd "$1" && exec "$2" list old.test.goose' _ "$out/redesign_proj" "$PWD/goose-test"
must_grep redesign_named 'use t.it instead of t.named'
printf 'fn old(t: Test&) { t.generated(1) { i, r => t.check(true); }; }\n' > "$out/redesign_proj/old.test.goose"
run_status redesign_generated 3 bash -c 'cd "$1" && exec "$2" list old.test.goose' _ "$out/redesign_proj" "$PWD/goose-test"
must_grep redesign_generated 'use t.each(n, true) instead of t.generated'

# M9: list, list --rows, check, verify, summary, JSONL and JUnit counts agree.
run_status M9_counts 0 ./goose-test run tests/feedback/counts.test.goose --native --quiet --json "$out/counts.jsonl" --junit "$out/counts.xml"
must_grep M9_counts '4 passed, 0 failed, 0 skipped; 3 iterations; functions=2, assertions=4'
grep -Fq '{"type":"summary","backend":"native","suite":"tests/feedback/counts.test.goose","passed":4,"failed":0,"skipped":0,"pending":0,"approved":0,"functions":2,"iterations":3,"assertions":4,"seed":1,"scope":"suite","selected":2,"executed":2,"stale":0}' "$out/counts.jsonl" || fail 'M9 JSON summary mismatch'
must_line_count M9_json "$out/counts.jsonl" 5
grep -Fq '<testsuite tests="4" failures="0" skipped="0" pending="0" approved="0" functions="2" iterations="3" assertions="4" suite="tests/feedback/counts.test.goose" backend="native">' "$out/counts.xml" || fail 'M9 JUnit counts mismatch'
run_status M9_check 0 ./goose-test check tests/feedback/counts.test.goose
run_status M9_list 0 ./goose-test list tests/feedback/counts.test.goose
must_line_count M9_list "$out/M9_list.log" 2
run_status M9_rows 0 ./goose-test list tests/feedback/counts.test.goose --rows
must_log_lines M9_rows 4
run_status M9_verify 0 ./goose-test verify tests/feedback/counts.test.goose --jobs 2 --verbose --json "$out/verify.jsonl" --junit "$out/verify.xml"
must_grep M9_verify '[debug] 4 passed, 0 failed, 0 skipped; 3 iterations; functions=2, assertions=4'
must_grep M9_verify '[native] 4 passed, 0 failed, 0 skipped; 3 iterations; functions=2, assertions=4'
grep -Fq '"backend":"debug"' "$out/verify.jsonl" || fail 'M9 verify JSON missing debug label'
grep -Fq '"backend":"native"' "$out/verify.jsonl" || fail 'M9 verify JSON missing native label'
must_line_count M9_verify_json "$out/verify.jsonl" 10
file_count M9_verify_xml "$out/verify.xml" 'backend="debug"' 1
file_count M9_verify_xml "$out/verify.xml" 'backend="native"' 1
run_status M9_verify_many 0 ./goose-test verify-many tests/feedback/counts.test.goose tests/feedback/labels.test.goose --suite-jobs 2 --jobs 2 --quiet --json "$out/many.jsonl" --junit "$out/many.xml"
must_grep M9_verify_many 'aggregate: 22 passed, 0 failed, 0 skipped; 20 iterations; functions=6, assertions=22, pending=0, approved=0, suites=2'
must_line_count M9_many_json "$out/many.jsonl" 26
file_count M9_many_xml "$out/many.xml" '<testsuite ' 4
file_count M9_many_xml "$out/many.xml" '<testsuites>' 1
grep -Fq '<testsuite tests="4" failures="0" skipped="0" pending="0" approved="0" functions="2" iterations="3" assertions="4" suite="tests/feedback/counts.test.goose" backend="debug">' "$out/many.xml" || fail 'M9 verify-many XML missing debug suite'
grep -Fq '<testsuite tests="7" failures="0" skipped="0" pending="0" approved="0" functions="1" iterations="7" assertions="7" suite="tests/feedback/labels.test.goose" backend="native">' "$out/many.xml" || fail 'M9 verify-many XML missing native suite'
run_status M9_verify_many_fail 3 ./goose-test verify-many tests/feedback/counts.test.goose tests/feedback/helper_bad.test.goose --suite-jobs 2 --jobs 2 --quiet --json "$out/many_fail.jsonl" --junit "$out/many_fail.xml"
must_grep M9_verify_many_fail '[debug] FAIL tests/feedback/helper_bad.test.goose: suite failed before running (exit 3)'
must_grep M9_verify_many_fail '[native] FAIL tests/feedback/helper_bad.test.goose: suite failed before running (exit 3)'
must_grep M9_verify_many_fail '[debug] goose runtime error: tests/feedback/helper_bad.test.goose:2: helper helper is not allowed in a .test.goose file; move it to a .goose module and import it; every top-level fn must be fn helper(t: Test&)'
must_grep M9_verify_many_fail '[native] goose runtime error: tests/feedback/helper_bad.test.goose:2: helper helper is not allowed in a .test.goose file; move it to a .goose module and import it; every top-level fn must be fn helper(t: Test&)'
must_grep M9_verify_many_fail 'aggregate: 8 passed, 2 failed, 0 skipped; 6 iterations; functions=4, assertions=8, pending=0, approved=0, suites=2'
must_grep M9_verify_many_fail '[debug] 0 passed, 1 failed, 0 skipped; 0 iterations; functions=0, assertions=0, pending=0, approved=0, seed=1'
must_line_count M9_many_fail_json "$out/many_fail.jsonl" 14
grep -Fq '{"type":"summary","backend":"debug","suite":"tests/feedback/helper_bad.test.goose","passed":0,"failed":1,"skipped":0,"pending":0,"approved":0,"functions":0,"iterations":0,"assertions":0,"seed":1,"scope":"suite","selected":0,"executed":0,"stale":0}' "$out/many_fail.jsonl" || fail 'M9 verify-many fail JSON missing debug boundary'
grep -Fq '{"name":"suite error","backend":"debug","status":"fail","iterations":0,"ns":0,"message":"suite failed before running (exit 3)"}' "$out/many_fail.jsonl" || fail 'M9 verify-many fail JSON missing debug event'
file_count M9_many_fail_xml "$out/many_fail.xml" '<testsuite ' 4
file_count M9_many_fail_xml "$out/many_fail.xml" 'suite="tests/feedback/helper_bad.test.goose" backend="native">' 1

# M10: verify prefixes PASS lines and summaries with backend labels; reports
# retain both backends instead of overwriting the first.
run_status M10_verify 0 ./goose-test verify tests/feedback/counts.test.goose --jobs 2 --verbose
must_grep M10_verify '[debug] PASS tests/feedback/counts > plain'
must_grep M10_verify '[native] PASS tests/feedback/counts > plain'
must_grep_count M10_verify 'passed, 0 failed, 0 skipped; 3 iterations; functions=2, assertions=4' 2
must_grep M10_verify '[debug] 4 passed'
must_grep M10_verify '[native] 4 passed'

# M11, M14: check validates native link and reports helper preflight once with
# the actionable generic signature; missing symbols fail with exit 3.
run_status M11_link_check 3 ./goose-test check tests/feedback/link_fail.test.goose
must_grep M11_link_check 'Native compile/link failed: tests/feedback/link_fail.test.goose (native)'
must_grep M11_link_check 'undefined reference to `gt_missing_symbol_for_link_check'
must_grep_count M11_link_check 'Native compile/link failed' 1
run_status M11_link_list 1 ./goose-test list tests/feedback/link_fail.test.goose
must_grep M11_link_list "unresolved reference to 'gt_missing_symbol_for_link_check'"
must_not_grep M11_link_list 'tests/feedback/link_fail > link'
run_status M14_helper_bad 3 ./goose-test check tests/feedback/helper_bad.test.goose
must_grep M14_helper_bad 'tests/feedback/helper_bad.test.goose:2: helper helper is not allowed in a .test.goose file; move it to a .goose module and import it; every top-level fn must be fn helper(t: Test&)'
must_grep_count M14_helper_bad 'move it to a .goose module' 1
run_status M14_helper_good 0 ./goose-test check tests/feedback/helper_good.test.goose

# M12, M17: skipped-only runs exit 4, opt-in exits, skip reasons name the env
# variable, and one game layout variable accepts newline-separated roots.
run_status M12_skip 4 ./goose-test run tests/feedback/env_gate.test.goose --debug --quiet --permissive
must_grep M12_skip 'SKIP tests/feedback/env gate > sample roots: sample external root checks: set GOOSE_TEST_SAMPLE_ROOTS'
must_grep M12_skip '0 passed, 0 failed, 1 skipped; 0 iterations'
must_grep M12_skip 'UNRUN: no passing outcomes'
run_status M12_allow 0 ./goose-test run tests/feedback/env_gate.test.goose --debug --quiet --allow-skipped
must_grep M12_allow '0 passed, 0 failed, 1 skipped'
run_status M12_fail 1 ./goose-test run tests/feedback/env_gate.test.goose --debug --quiet
must_grep M12_fail 'unexpected skip'
run_status M17_roots 0 env GOOSE_TEST_SAMPLE_ROOTS=$'/tmp/sample-a\n/tmp/sample-b' ./goose-test run tests/feedback/env_gate.test.goose --native --quiet
must_grep M17_roots '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=1'

# M13: fixture_path/repo_root and runtime read_fixture helpers. Goose only
# accepts embed_file with a string literal (demonstrated in the docs).
run_status M13_fixtures 0 ./goose-test run tests/feedback/fixtures.test.goose --native --quiet
must_grep M13_fixtures '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=12'

# M15: deterministic seed in failures, minimal non-monotone and multi-variable
# counterexamples, boundary/pair/string/byte helpers.
run_status M15_properties 0 ./goose-test run tests/feedback/properties.test.goose --native --quiet --seed 9
must_grep M15_properties '13 passed, 0 failed, 0 skipped; 30 iterations; functions=8, assertions=32'
must_grep M15_properties 'seed=9'
run_status M15_shrink 1 ./goose-test run tests/feedback/shrink_fail.test.goose --native --seed 1 --quiet
must_grep M15_shrink 'FAIL tests/feedback/shrink fail > int range > seed=1,case=0: tests/feedback/shrink_fail.test.goose:4: --seed 1 --case 0: counterexample 13, shrunk to 1 (range 0..20)'
must_grep M15_shrink 'FAIL tests/feedback/shrink fail > int pair > seed=1,case=4: tests/feedback/shrink_fail.test.goose:5: --seed 1 --case 4: counterexample (2, 1), shrunk to (2, 1)'
must_grep M15_shrink 'FAIL tests/feedback/shrink fail > bytes: tests/feedback/shrink_fail.test.goose:6: failure: --seed 1: counterexample 8 bytes, shrunk to 1 bytes: !'
must_grep M15_shrink 'FAIL tests/feedback/shrink fail > custom shrink: tests/feedback/shrink_fail.test.goose:7: failure: --seed 1: counterexample 9, shrunk to 4'
for run in 1 2; do
    rc=0
    ./goose-test run tests/feedback/shrink_fail.test.goose --native --seed 1 --filter tests/feedback/shrink_fail::int_range >"$out/shrink$run.log" 2>/dev/null || rc=$?
    if (( rc != 1 )); then fail "M15 deterministic run $run: exit $rc"; fi
done
if ! diff -u "$out/shrink1.log" "$out/shrink2.log" >"$out/shrink.diff"; then fail 'M15: seed/case output is not deterministic'; fi
must_grep shrink1 '--seed 1 --case 0: counterexample 13, shrunk to 1'

# Helper validation errors report the calling suite line, not framework internals.
run_status L1_locations 1 ./goose-test run tests/feedback/locations.test.goose --native --quiet
must_grep L1_locations 'locations.test.goose:5: failure: empty parameter range'
must_grep L1_locations 'locations.test.goose:8: failure: expected nonempty alphabet'
must_grep L1_locations 'locations.test.goose:11: failure: empty parameter range'
must_grep L1_locations 'locations.test.goose:14: failure: empty parameter range'
must_grep L1_locations 'locations.test.goose:17: failure: invalid it name: '
must_grep L1_locations 'locations.test.goose:20: failure: invalid assertion expectation'
must_grep L1_locations 'locations.test.goose:23: failure: done_row requires a row'
must_grep L1_locations 'locations.test.goose:26: failure: expected a relative fixture path'
must_grep L1_locations 'locations.test.goose:29: failure: cannot start or capture /definitely/not/a/binary'
must_grep L1_locations 'locations.test.goose:32: failure: expected empty value, got out'
must_grep L1_locations 'locations.test.goose:36: failure: sandbox already sets cwd'
must_grep L1_locations 'locations.test.goose:41: failure: duplicate it name: same'
must_grep L1_locations '1 passed, 12 failed, 0 skipped; 1 iterations; functions=12, assertions=4'
must_not_grep L1_locations 'testing/testing.goose:'
must_not_grep L1_locations 'process/process.goose:'

# R1: runner aggregation, early-failure reports, report paths, rows and project list.
run_status R1_verify_compile 3 ./goose-test verify tests/feedback/helper_bad.test.goose --quiet --json "$out/vcompile.jsonl" --junit "$out/vcompile.xml"
grep -Fq '{"name":"suite error","backend":"debug","status":"fail","iterations":0,"ns":0,"message":"suite failed before running (exit 3)"}' "$out/vcompile.jsonl" || fail 'R1 verify compile JSON missing debug event'
grep -Fq '"type":"summary","backend":"debug","suite":"tests/feedback/helper_bad.test.goose","passed":0,"failed":1' "$out/vcompile.jsonl" || fail 'R1 verify compile JSON missing debug summary'
grep -Fq '<testcase name="suite error" classname="debug"><failure>suite failed before running (exit 3)</failure></testcase>' "$out/vcompile.xml" || fail 'R1 verify compile JUnit missing debug failure'
run_status R1_timeout_report 124 ./goose-test run tests/hostile.test.goose --filter tests/hostile::spin --timeout 1 --json "$out/timeout.jsonl" --junit "$out/timeout.xml"
grep -Fq '{"name":"suite error","backend":"native","status":"fail","iterations":0,"ns":0,"message":"suite timed out after 1s"}' "$out/timeout.jsonl" || fail 'R1 timeout JSON missing failure event'
grep -Fq '"type":"summary","backend":"native","suite":"tests/hostile.test.goose","passed":0,"failed":1' "$out/timeout.jsonl" || fail 'R1 timeout JSON missing summary'
grep -Fq '<failure>suite timed out after 1s</failure>' "$out/timeout.xml" || fail 'R1 timeout JUnit missing failure'
run_status R1_verify_rc 1 ./goose-test verify tests/feedback/verify_rc.test.goose --quiet --json "$out/vrc.jsonl" --junit "$out/vrc.xml" --permissive
must_grep R1_verify_rc '[debug] 0 passed, 1 failed, 0 skipped'
must_grep R1_verify_rc '[native] UNRUN: no passing outcomes'
grep -Fq '"backend":"debug"' "$out/vrc.jsonl" || fail 'R1 verify rc JSON missing debug'
grep -Fq '"backend":"native"' "$out/vrc.jsonl" || fail 'R1 verify rc JSON missing native'
rm -f .cache/goose/history/tests/feedback/history_union.test.goose.failed
run_status R1_history_union 1 ./goose-test verify tests/feedback/history_union.test.goose --quiet
must_grep R1_history_union '[debug] 0 passed, 1 failed'
must_grep R1_history_union '[native] 1 passed, 0 failed'
grep -Fqx 'tests/feedback/history_union::backend_split debug' .cache/goose/history/tests/feedback/history_union.test.goose.failed || fail 'R1 verify history lost debug failure after native pass'
run_status R1_history_many 1 ./goose-test verify-many tests/feedback/history_union.test.goose --quiet
grep -Fqx 'tests/feedback/history_union::backend_split debug' .cache/goose/history/tests/feedback/history_union.test.goose.failed || fail 'R1 verify-many history lost debug failure after native pass'
run_status R1_history_replay 0 ./goose-test run tests/feedback/history_union.test.goose --failed --native --quiet
must_grep R1_history_replay '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=1'
grep -Fqx 'tests/feedback/history_union::backend_split debug' .cache/goose/history/tests/feedback/history_union.test.goose.failed || fail 'native replay erased a debug failure'
run_status replay_default 1 ./goose-test run tests/feedback/history_union.test.goose --failed --quiet
must_grep replay_default 'debug only'
run_status R1_vm_filter 0 ./goose-test verify-many tests/feedback/counts.test.goose tests/feedback/labels.test.goose --filter tests/feedback/counts::plain --quiet
must_grep R1_vm_filter 'aggregate: 2 passed, 0 failed, 0 skipped; 0 iterations; functions=2, assertions=2, pending=0, approved=0, suites=1'
must_not_grep R1_vm_filter 'labels.test.goose'
run_status R1_vm_nomatch 2 ./goose-test verify-many tests/feedback/counts.test.goose tests/feedback/labels.test.goose --filter tests/feedback/counts::nomatch_xyz --quiet
must_grep R1_vm_nomatch 'No matching tests'
run_status R1_vm_failfast 1 ./goose-test verify-many tests/negative.test.goose tests/feedback/counts.test.goose --suite-jobs 1 --fail-fast --quiet
must_grep R1_vm_failfast 'aggregate: 0 passed, 2 failed, 0 skipped; 0 iterations; functions=2, assertions=2, pending=0, approved=0, suites=1'
must_not_grep R1_vm_failfast 'tests/feedback/counts::'
run_status R1_vm_skip_pass 0 ./goose-test verify-many tests/feedback/env_gate.test.goose tests/feedback/counts.test.goose --suite-jobs 2 --quiet --allow-skipped
must_grep R1_vm_skip_pass 'aggregate: 8 passed, 0 failed, 2 skipped; 6 iterations; functions=6, assertions=8, pending=0, approved=0, suites=2'
run_status R1_bad_report 2 ./goose-test run tests/feedback/counts.test.goose --json "$out/no-such-dir/report.jsonl" --quiet
must_grep R1_bad_report 'Cannot write JSON report:'
run_status R1_bad_agg 2 ./goose-test verify-many tests/feedback/counts.test.goose --junit "$out/no-such-dir/report.xml" --quiet
must_grep R1_bad_agg 'Cannot write JUnit report:'
must_not_grep R1_bad_agg 'tests/feedback/counts::'
run_status R1_rows_filter 2 ./goose-test list tests/feedback/labels.test.goose --rows --filter 'tests/feedback/labels::labels[absent]'
must_grep R1_rows_filter 'no rows matched'
must_not_grep R1_rows_filter 'tests/feedback/labels::labels'
run_status R1_rows_case 2 ./goose-test list tests/feedback/labels.test.goose --rows --case 999
must_grep R1_rows_case 'no rows matched'
must_not_grep R1_rows_case 'tests/feedback/labels::labels'
repo=$PWD
mkdir -p "$out/proj/tests"
: > "$out/proj/goose-test.conf"
printf 'fn dup(t: Test&) {}\nfn dup(t: Test&) {}\n' > "$out/proj/tests/dup.test.goose"
run_status R1_proj_dup 3 bash -c 'cd "$1" && exec "$2" --list' _ "$out/proj" "$repo/goose-test"
must_grep R1_proj_dup 'duplicate test: dup'
rm "$out/proj/tests/dup.test.goose"
printf 'fn ok(t: Test&) {}\n' > "$out/proj/tests/std.test.goose"
run_status R1_proj_reserved 3 bash -c 'cd "$1" && exec "$2" --list' _ "$out/proj" "$repo/goose-test"
must_grep R1_proj_reserved 'suite module name conflicts with framework package: std'
rm -rf .cache/goose/feedback-snapshot .cache/goose/history/tests/feedback/snapshot.test.goose.approved
mkdir -p "$out/short/tests"
: > "$out/short/goose-test.conf"
printf 'import testing;\nimport process;\nfn short_process(t: Test&) { let _ = t.command(["/bin/true"]); }\n' > "$out/short/tests/process.test.goose"
printf 'import testing;\nfn short_testing(t: Test&) { t.check(true); }\n' > "$out/short/tests/testing.test.goose"
printf 'import testing;\nimport process;\nfn short_sibling(t: Test&) { let _ = t.command(["/bin/true"]); }\n' > "$out/short/tests/foo.test.goose"
for suite in process testing foo; do
    run_status "R3_short_$suite" 0 bash -c 'cd "$1" && exec "$2" run "tests/$3.test.goose" --native --quiet' _ "$out/short" "$repo/goose-test" "$suite"
    must_grep "R3_short_$suite" '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=1'
done
run_status R2_preserve_return 1 ./goose-test run tests/feedback/preserve_return.test.goose --native --quiet
must_grep R2_preserve_return 'FAIL tests/feedback/preserve return > preserve done row modified > modified: tests/feedback/preserve_return.test.goose:9:'
must_grep R2_preserve_return 'first difference at byte 0'
must_grep R2_preserve_return '1 passed, 1 failed, 0 skipped; 2 iterations; functions=2, assertions=2'
run_status R1_verify_approve 0 ./goose-test verify tests/feedback/snapshot.test.goose --approve --verbose
must_grep R1_verify_approve '[native] APPROVE tests/feedback/snapshot > snapshot:'
must_grep R1_verify_approve '[native] 1 passed, 0 failed'
grep -Fq 'suite tests/feedback/snapshot.test.goose label native' .cache/goose/history/tests/feedback/snapshot.test.goose.approved || fail 'R1 approval log missing native entry'
if [[ $(grep -Fc 'suite tests/feedback/snapshot.test.goose' .cache/goose/history/tests/feedback/snapshot.test.goose.approved) != 1 ]]; then fail 'R1 approval log duplicated entries'; fi

printf original >.cache/goose/feedback-snapshot/first
printf native >.cache/goose/feedback-snapshot/second
run_status conflict 1 ./goose-test verify tests/feedback/approval.test.goose --filter tests/feedback/approval::agreement --approve --json "$out/conflict"
must_grep conflict 'snapshot disagreement between debug and native'
must_file_grep "$out/conflict" '"status":"fail"'
[[ $(cat .cache/goose/feedback-snapshot/first) == original ]] || fail 'published a candidate before agreement'
[[ $(cat .cache/goose/feedback-snapshot/second) == native ]] || fail 'modified a disputed snapshot'
run_status incomplete 1 ./goose-test run tests/feedback/approval.test.goose --filter tests/feedback/approval::incomplete --approve
[[ $(cat .cache/goose/feedback-snapshot/first) == original ]] || fail 'failed test approved a snapshot'
run_status duplicate_snapshot 1 ./goose-test run tests/feedback/approval.test.goose --filter tests/feedback/approval::duplicate --approve
must_grep duplicate_snapshot 'duplicate snapshot destination'
# M16: docs paths and commands exist (full docs are also run manually).
for doc in README.md API.md docs/plan.md; do
    if [[ ! -f $doc ]]; then fail "M16: missing doc $doc"; fi
done
must_file_grep README.md 'raw_args'
must_file_grep README.md 'verify-many'
must_file_grep README.md 'list SUITE --rows'
must_file_grep docs/plan.md 'verify-many'
must_file_grep API.md 'embed_file'

# m1: multiple cases tables share global row IDs while callbacks use local offsets.
run_status m1_cases 1 ./goose-test run tests/feedback/cases.test.goose --native --verbose
must_grep m1_cases 'PASS tests/feedback/cases > two tables > 0'
must_grep m1_cases 'FAIL tests/feedback/cases > two tables > 1'
must_grep m1_cases 'PASS tests/feedback/cases > two tables > 2'
must_grep m1_cases 'FAIL tests/feedback/cases > two tables > 3'
must_grep m1_cases '2 passed, 2 failed, 0 skipped; 4 iterations; functions=1, assertions=4'
run_status m1_case2 0 ./goose-test run tests/feedback/cases.test.goose --native --quiet --case 2
must_grep m1_case2 '1 passed, 0 failed, 0 skipped; 1 iterations'
run_status m1_case3 1 ./goose-test run tests/feedback/cases.test.goose --native --quiet --case 3
must_grep m1_case3 'FAIL tests/feedback/cases > two tables > 3: tests/feedback/cases.test.goose:6: --seed 1 --case 3: row '\''3'\'': expected 0, got 1'

run_status no_list_approve 2 ./goose-test list tests/feedback/snapshot.test.goose --rows --approve
run_status no_check_approve 2 ./goose-test check tests/feedback/snapshot.test.goose --approve
# m2: snapshot approval flow; missing snapshot fails without writing, --approve
# creates/updates with visible diff and reports approvals.
rm -rf .cache/goose/feedback-snapshot .cache/goose/history/tests/feedback/snapshot.test.goose.*
run_status m2_missing 1 ./goose-test run tests/feedback/snapshot.test.goose --native --quiet --json "$out/snap_missing.jsonl"
must_grep m2_missing 'snapshot.test.goose:8: failure: cannot read snapshot: '
must_grep m2_missing '(expected file; actual 10 bytes new value\n) [snapshot review]'
if [[ -e .cache/goose/feedback-snapshot/snapshot.txt ]]; then fail 'm2: missing snapshot was written without --approve'; fi
run_status m2_create 0 ./goose-test run tests/feedback/snapshot.test.goose --native --quiet --approve --json "$out/snap_create.jsonl" --junit "$out/snap_create.xml"
must_grep m2_create 'SNAPSHOT CREATED '
grep -Fq '"approved":1' "$out/snap_create.jsonl" || fail 'm2 create JSON missing approved=1'
grep -Fq 'approved="1"' "$out/snap_create.xml" || fail 'm2 create JUnit missing approved=1'
[[ $(cat .cache/goose/feedback-snapshot/snapshot.txt) == 'new value' ]] || fail 'm2: created snapshot content mismatch'
grep -Fq 'suite tests/feedback/snapshot.test.goose label ' .cache/goose/history/tests/feedback/snapshot.test.goose.approved || fail 'm2: approval history missing suite/label'
grep -Fq '.cache/goose/feedback-snapshot/snapshot.txt' .cache/goose/history/tests/feedback/snapshot.test.goose.approved || fail 'm2: approval history missing snapshot path'
run_status m2_unchanged 0 ./goose-test run tests/feedback/snapshot.test.goose --native --quiet
must_grep m2_unchanged 'approved=0'
run_status m2_changed 1 env GT_SNAPSHOT_VALUE=$'changed value\n' ./goose-test run tests/feedback/snapshot.test.goose --native --quiet
must_grep m2_changed 'first difference at byte 0 (expected 10 bytes, got 14)'
[[ $(cat .cache/goose/feedback-snapshot/snapshot.txt) == 'new value' ]] || fail 'm2: snapshot overwritten without --approve'
run_status m2_update 0 env GT_SNAPSHOT_VALUE=$'changed value\n' ./goose-test run tests/feedback/snapshot.test.goose --native --quiet --approve
must_grep m2_update 'SNAPSHOT UPDATED '
must_grep m2_update 'first difference at byte 0 (expected 10 bytes, got 14)'
[[ $(cat .cache/goose/feedback-snapshot/snapshot.txt) == 'changed value' ]] || fail 'm2: approved snapshot content mismatch'
must_grep_count m2_update 'SNAPSHOT UPDATED' 1

# m4: approved early row exit; bare return still fails and names the row.
run_status m4_done_row 1 ./goose-test run tests/feedback/done_row.test.goose --native --verbose
must_grep m4_done_row 'PASS tests/feedback/done row > early > has space'
must_grep m4_done_row "FAIL tests/feedback/done row > bare: incomplete callback: bare return escaped row 'early exit'; use t.done_row() or t.omit(Omit.Skip, reason)"
run_status nested 0 ./goose-test verify tests/feedback/done_row.test.goose --filter tests/feedback/done_row::nested --strict --verbose
must_grep_count nested '1 passed, 0 failed' 2
must_grep m4_done_row '2 passed, 1 failed, 0 skipped'
run_status m4_early 0 ./goose-test run tests/feedback/done_row.test.goose --native --quiet --filter tests/feedback/done_row::early
must_grep m4_early '1 passed, 0 failed, 0 skipped'

# m5, m6: benchmark fixtures compile, benchmark tool exists, verify-many and
# quiet aggregate reporting are covered above.
run_status m5_rows 0 ./goose-test check bench/rows.test.goose
run_status m5_split 0 ./goose-test check bench/split.test.goose
if [[ ! -x tools/benchmark.sh ]]; then fail 'm6: tools/benchmark.sh is not executable'; fi
must_file_grep README.md 'make bench'
must_file_grep docs/plan.md 'tools/benchmark.sh'

run_status strict_pending 1 ./goose-test verify tests/feedback/policy.test.goose --strict --jobs 2
must_grep_count strict_pending '1 passed, 5 failed, 0 skipped' 2
must_grep_count strict_pending 'unexpected pending' 10
run_status normal_pending 0 ./goose-test verify tests/feedback/policy.test.goose --permissive --verbose
must_grep_count normal_pending 'pending=5' 2

# m7: pending/xfail are separate outcomes and never counted as passed.
run_status m7_pending 4 ./goose-test run tests/feedback/pending.test.goose --debug --quiet --json "$out/pending.jsonl" --junit "$out/pending.xml" --permissive
must_grep m7_pending 'PENDING tests/feedback/pending > pending: not ready'
must_grep m7_pending 'PENDING tests/feedback/pending > xfail: pending: known bug (tests/feedback/pending.test.goose:4: failure: expected 2, got 3)'
must_grep m7_pending '0 passed, 0 failed, 0 skipped; 0 iterations; functions=2, assertions=1, pending=2'
grep -Fq '"status":"pending"' "$out/pending.jsonl" || fail 'm7 JSON missing pending status'
grep -Fq '<testsuite tests="2" failures="0" skipped="2" pending="2"' "$out/pending.xml" || fail 'm7 JUnit skipped count must include pending'
grep -Fq '<skipped type="pending" message="not ready"/>' "$out/pending.xml" || fail 'm7 JUnit missing pending status'
if grep -Fq '"status":"pass"' "$out/pending.jsonl"; then fail 'm7 pending was counted as pass'; fi
run_status m7_allow 0 ./goose-test run tests/feedback/pending.test.goose --debug --quiet --allow-skipped
run_status m7_fail 1 ./goose-test run tests/feedback/pending.test.goose --debug --quiet
must_grep m7_fail 'unexpected pending'
run_status m7_xpass 1 ./goose-test run tests/feedback/xpass.test.goose --debug --quiet
must_grep m7_xpass 'unexpected pass (XPASS): should fail'
run_status xfail_edges 4 ./goose-test run tests/feedback/xfail_edges.test.goose --native --quiet --json "$out/xfail_edges.jsonl" --junit "$out/xfail_edges.xml" --permissive
must_grep xfail_edges 'SKIP tests/feedback/xfail edges > xf skip: skip inside'
must_grep xfail_edges 'PENDING tests/feedback/xfail edges > xf pending: pending inside'
must_grep xfail_edges 'SKIP tests/feedback/xfail edges > xf row skip > r: skip inside'
must_grep xfail_edges 'PENDING tests/feedback/xfail edges > xf nested: pending: inner ('
must_grep xfail_edges '0 passed, 0 failed, 2 skipped; 1 iterations; functions=4, assertions=1, pending=2'
grep -Fq '<testsuite tests="4" failures="0" skipped="4" pending="2"' "$out/xfail_edges.xml" || fail 'xfail_edges JUnit skipped count'
grep -Fq '<testcase name="tests/feedback/xfail edges &gt; xf skip" classname="native"><skipped type="skip" message="skip inside"/></testcase>' "$out/xfail_edges.xml" || fail 'xfail_edges emitted a duplicate skipped element'
grep -Fq '<testcase name="tests/feedback/xfail edges &gt; xf pending" classname="native"><skipped type="pending" message="pending inside"/></testcase>' "$out/xfail_edges.xml" || fail 'xfail_edges did not keep pending'
must_line_count xfail_edges_json "$out/xfail_edges.jsonl" 5
run_status bare_second 1 ./goose-test run tests/feedback/row_edges.test.goose --native --quiet --filter tests/feedback/row_edges::bare_second
must_grep bare_second "incomplete callback: bare return escaped row 'second'; use t.done_row() or t.omit(Omit.Skip, reason)"
must_not_grep bare_second 'firstsecond'
run_status bare_numeric 1 ./goose-test run tests/feedback/row_edges.test.goose --native --quiet --filter tests/feedback/row_edges::bare_numeric
must_grep bare_numeric "incomplete callback: bare return escaped row '1'; use t.done_row() or t.omit(Omit.Skip, reason)"
must_not_grep bare_numeric "escaped row '01'"
run_status expect_skip 0 ./goose-test run tests/feedback/expect_skip.test.goose --native --quiet --allow-skipped
must_grep expect_skip '2 passed, 0 failed, 1 skipped; 4 iterations; functions=2, assertions=2, pending=1'
must_not_grep expect_skip 'expected 2 assertions'
run_status timing 1 ./goose-test run tests/feedback/timing.test.goose --native --timings --quiet
row_ns=$(sed -n 's/^tests\/feedback\/timing > timing > seed=1,case=1: \([0-9][0-9]*\) ns$/\1/p' "$out/timing.log" | head -1)
if [[ -z $row_ns || $row_ns -ge 80000000 ]]; then fail "timing: generated row reported $row_ns ns"; fi
run_status m7_project_skip 4 ./goose-test run tests/feedback/legacy_mode.test.goose --native --quiet --permissive
must_grep m7_project_skip 'SKIP tests/feedback/legacy mode > legacy mode: legacy mode; set GOOSE_TEST_LEGACY_MODE=1'
run_status m7_project_pending 4 env GOOSE_TEST_LEGACY_MODE=1 ./goose-test run tests/feedback/legacy_mode.test.goose --native --quiet --permissive
must_grep m7_project_pending 'PENDING tests/feedback/legacy mode > legacy mode: pending: legacy expectation: current produces 3 (tests/feedback/legacy_mode.test.goose:9: failure: expected 2, got 3)'
must_grep m7_project_pending '0 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=1, pending=1'
run_status m7_project_allow 0 env GOOSE_TEST_LEGACY_MODE=1 ./goose-test run tests/feedback/legacy_mode.test.goose --native --quiet --allow-skipped
must_grep m7_project_allow '0 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=1, pending=1'

run_status reduced 1 ./goose-test verify tests/feedback/reduced.test.goose --strict
must_grep_count reduced '2 passed, 6 failed' 2
for message in 'incomplete callback' 'invalid it name: ' 'cannot write fixture' 'expected nonzero status and diagnostic' 'no assertions' 'empty parameter range'; do
    must_grep_count reduced "$message" 2
done
mkdir -p "$out/badproj"
: > "$out/badproj/goose-test.conf"
cat >"$out/badproj/bad_site.test.goose" <<'GOOSE'
import testing;
fn bad(t: Test&) { let _ = t.temp_dir("dir", Scratch.Shared, "root"); }
GOOSE
run_status bad_site 3 bash -c 'cd "$1" && exec "$2" check bad_site.test.goose' _ "$out/badproj" "$repo/goose-test"
must_grep bad_site 'Site'

run_status api 0 ./goose-test verify tests/feedback/api.test.goose --strict --verbose
must_grep_count api '3 passed, 0 failed' 2
run_status api_fail 1 ./goose-test verify tests/feedback/api_fail.test.goose --json "$out/api_fail.jsonl"
must_grep_count api_fail '0 passed, 12 failed' 2
file_count api_check "$out/api_fail.jsonl" '"check":"check"' 10
file_count api_equal "$out/api_fail.jsonl" '"check":"equal"' 6
for check in is_sorted is_unique require_some items_equal; do
    file_count "api_$check" "$out/api_fail.jsonl" "\"check\":\"$check\"" 2
done
must_grep_count api_fail 'duplicate at indices 0 and 2: 1' 2
must_grep_count api_fail 'missing occurrence at expected index 1' 2
must_grep_count api_fail 'expected present reference [required]' 2
run_status helper_sandbox 3 ./goose-test check tests/feedback/helper_sandbox.test.goose
must_grep helper_sandbox 'tests/feedback/helper_sandbox.test.goose:2: helper root is not allowed in a .test.goose file; move it to a .goose module and import it; every top-level fn must be fn root(t: Test&)'

if (( failures > 0 )); then
    echo "feedback: $failures check(s) failed" >&2
    exit 1
fi
echo 'feedback: all migration feedback checks passed'
