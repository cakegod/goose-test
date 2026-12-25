#!/usr/bin/env bash
# Framework regression tests named by migration feedback point.
# Each block fails before its fix.
set -uo pipefail
mkdir -p .cache/goose
out=$(mktemp -d .cache/goose/feedback-XXXXXXXX)
cleanup() {
    rm -rf "$out" .cache/goose/feedback-snapshot
    rm -f .cache/goose/history/tests/feedback/*.failed .cache/goose/history/tests/feedback/*.approved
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
run_status B1_collision 0 ./goose-test run tests/collision.goose --native --jobs 2 --quiet
must_grep B1_collision '1 passed, 0 failed, 0 skipped; 0 iterations'
run_status B1_package 0 ./goose-test run tests/feedback/process.goose --native --quiet
must_grep B1_package '1 passed, 0 failed, 0 skipped; 0 iterations'

# B2, B3, B4: private same_json, ProcessOptions/Command and fixture/put
# must not collide with project helpers in imported packages.
run_status B2_B3_B4_imports 0 ./goose-test run tests/feedback/imports.goose --native --quiet
must_grep B2_B3_B4_imports '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=5'

# M1: suite argv after -- reach t.raw_args() on both backends,
# and the runner passes the trailing count, not a fixed argv layout.
run_status M1_args 0 ./goose-test verify tests/feedback/args.goose --jobs 2 --verbose -- alpha 'beta gamma'
must_grep M1_args '[debug] 1 passed, 0 failed, 0 skipped'
must_grep M1_args '[native] 1 passed, 0 failed, 0 skipped'
run_status M1_args_empty 0 ./goose-test verify tests/feedback/args_empty.goose --jobs 2 --verbose
must_grep M1_args_empty '[debug] 1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=1'
must_grep M1_args_empty '[native] 1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=1'

# M2: t.check(false, reason) records one assertion and --strict accepts a fail-only test.
run_status M2_failcount 1 ./goose-test run tests/feedback/failcount.goose --debug --strict --quiet
must_grep M2_failcount 'FAIL failcount::test_fail_only: failcount.goose:5: failure: explicit failure'
must_grep M2_failcount 'assertions=1'
must_not_grep M2_failcount 'no assertions'

# M3: assertion failures include test, file, line, expected, actual and reason.
M3_cases=(
  'test_is_true|messages.goose:3:|expected true, got false|[reason one]|'
  'test_prefix|messages.goose:4:|comparison failed: actual item, expected gem|[prefix reason]|'
  'test_row|messages.goose:5:|row '\''has space'\'': expected 2, got 1|[eq reason]|messages::test_row[has%20space]'
  'test_approx_equal|messages.goose:6:|expected 2.0 +/- 0.1, got 1.0|[tol reason]|'
  'test_contains|messages.goose:7:|comparison failed: actual abc, expected zz|[needle reason]|'
)
for entry in "${M3_cases[@]}"; do
    IFS='|' read -r name p1 p2 p3 p4 <<<"$entry"
    run_status "M3_$name" 1 ./goose-test run tests/feedback/messages.goose --debug --filter "$name" --quiet
    must_grep "M3_$name" "FAIL messages::$name"
    must_grep "M3_$name" "$p1"
    must_grep "M3_$name" "$p2"
    must_grep "M3_$name" "$p3"
    if [[ -n $p4 ]]; then must_grep "M3_$name" "$p4"; fi
done

# M4, M5, m3: typed assertions, fixture helpers in testing and arbitrary links.
run_status M4_M5_assertions 0 ./goose-test run tests/feedback/assertions.goose --native --quiet
must_grep M4_M5_assertions '2 passed, 0 failed, 0 skipped; 0 iterations; functions=2, assertions=19'
run_status M4_M5_fixtures 0 ./goose-test run tests/feedback/fixtures.goose --native --quiet
must_grep M4_M5_fixtures '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=12'
run_status M4_m3_contains_fail 1 ./goose-test run tests/feedback/assertions_fail.goose --debug --filter test_contains_item --quiet
must_grep M4_m3_contains_fail 'assertions_fail.goose:3: failure: comparison failed: actual [1, 2], expected 3 [item reason]'
run_status M4_m3_same_items_fail 1 ./goose-test run tests/feedback/assertions_fail.goose --debug --filter test_items_equal --quiet
must_grep M4_m3_same_items_fail 'assertions_fail.goose:4: failure: item 1 differs: expected 3, got 2 [items reason]'
run_status M4_m3_less_fail 1 ./goose-test run tests/feedback/assertions_fail.goose --debug --filter test_less_than --quiet
must_grep M4_m3_less_fail 'assertions_fail.goose:5: failure: comparison failed: actual 3, expected 2 [less reason]'
run_status m3_same_file_fail 1 ./goose-test run tests/feedback/assertions_fail.goose --debug --filter test_file_id_equal --quiet
must_grep m3_same_file_fail 'assertions_fail.goose:10: failure: expected same file: '
must_grep m3_same_file_fail 'have different device/inode [identity reason]'

# M6: environment overlays ambient env; clear_environment replaces it.
run_status M6_env 0 env APP_BASE=kept ./goose-test verify tests/feedback/env.goose --jobs 2 --verbose
must_grep M6_env '[debug] 6 passed, 0 failed, 0 skipped'
must_grep M6_env '[native] 6 passed, 0 failed, 0 skipped'
run_status sandbox_options 0 ./goose-test run tests/feedback/sandbox.goose --native --quiet
must_grep sandbox_options '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=9'
run_status range_edges 0 ./goose-test run tests/feedback/range_edges.goose --native --quiet
must_grep range_edges '11 passed, 0 failed, 0 skipped; 20 iterations; functions=5, assertions=20'
must_not_grep range_edges 'division by zero'
run_status entries_newline 0 ./goose-test run tests/feedback/entries.goose --native --quiet
must_grep entries_newline '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=2'

# M7: t.expect failures show argv, cwd, env mode, stdout/stderr, bounded tail
# with explicit omitted-byte marker, and preserved scratch with --keep-failed.
run_status M7_diag 1 ./goose-test run tests/feedback/diagnostics.goose --debug --filter test_diag --quiet --keep-failed
must_grep M7_diag 'FAIL diagnostics::test_diag: diagnostics.goose:6: failure: expected exit 0, got 3'
must_grep M7_diag "argv: /bin/sh -c 'printf out; printf err >&2; exit 3'"
must_grep M7_diag 'cwd: /tmp'
must_grep M7_diag "env: inherit+overlay [GT_FLAG]"
must_not_grep M7_diag 'GT_FLAG=1'
must_grep M7_diag 'stdout (3 bytes): out'
must_grep M7_diag 'stderr (3 bytes): err'
must_grep M7_diag 'preserved scratch: '
preserved=$(sed -n 's/^Preserved fixtures: //p' "$out/M7_diag.log" | head -1)
if [[ -n $preserved && -d $preserved ]]; then rm -rf "$preserved"; else fail "M7_diag: preserved scratch missing: $preserved"; fi
run_status M7_long 1 ./goose-test run tests/feedback/diagnostics.goose --debug --filter test_long --quiet
must_grep M7_long 'expected exit 0, got 5'
must_grep M7_long 'stdout (3000 bytes): '
must_grep M7_long '[1464 bytes omitted]'
must_grep M7_long 'stderr (0 bytes): '
if (( $(wc -c <"$out/M7_long.log") > 6000 )); then fail "M7_long: output was not bounded"; fi

# M8, m1: display labels with spaces, duplicate suffixing, multiple tables,
# list --rows, JSON names and encoded/display filter selection.
run_status M8_labels 0 ./goose-test run tests/feedback/labels.goose --native --quiet --json "$out/labels.jsonl"
must_grep M8_labels '7 passed, 0 failed, 0 skipped; 7 iterations; functions=1, assertions=7'
grep -Fq 'labels::test_labels[Ice%20Nova]' "$out/labels.jsonl" || fail 'M8 JSON: missing encoded Ice Nova row'
grep -Fq 'labels::test_labels[dup#2]' "$out/labels.jsonl" || fail 'M8 JSON: missing duplicate suffix row'
must_line_count M8_json "$out/labels.jsonl" 8
run_status M8_list 0 ./goose-test list tests/feedback/labels.goose
must_grep M8_list 'labels::test_labels'
must_line_count M8_list "$out/M8_list.log" 1
run_status M8_rows 0 ./goose-test list tests/feedback/labels.goose --rows
must_grep M8_rows 'labels::test_labels[Ice%20Nova]'
must_grep M8_rows 'labels::test_labels[dup#2]'
must_grep M8_rows 'labels::test_labels[3]'
must_log_lines M8_rows 7
for filter in '=Ice Nova' 'Ice%20Nova'; do
    label="M8_filter_${filter// /_}"
    run_status "$label" 0 ./goose-test run tests/feedback/labels.goose --native --quiet --filter "labels::test_labels[$filter]"
    must_grep "$label" '1 passed, 0 failed, 0 skipped; 1 iterations'
done
run_status M8_filter_dup 0 ./goose-test run tests/feedback/labels.goose --native --quiet --filter 'labels::test_labels[dup]'
must_grep M8_filter_dup '1 passed, 0 failed, 0 skipped; 1 iterations'
run_status property_id 1 ./goose-test run tests/guards.goose --debug --filter 'guards::test_property[seed=12,case=1]'
must_grep property_id 'FAIL guards::test_property[seed=12,case=1]'
run_status mixed_rows 0 ./goose-test list tests/feedback/identity.goose --rows
for id in @1 1 1a same 'same#2'; do
    must_grep_count mixed_rows "identity::test_mixed[$id]" 1
    run_status exact 0 ./goose-test run tests/feedback/identity.goose --debug --filter "identity::test_mixed[$id]"
    must_grep exact '1 passed, 0 failed'
done
run_status display 0 ./goose-test verify tests/feedback/identity.goose --filter 'test_mixed[=same]' --verbose
must_grep_count display '3 passed, 0 failed' 2
run_status M8_filter_dup2 0 ./goose-test run tests/feedback/labels.goose --native --quiet --filter 'labels::test_labels[dup#2]'
must_grep M8_filter_dup2 '1 passed, 0 failed, 0 skipped; 1 iterations'
run_status M8_filter_numeric 0 ./goose-test run tests/feedback/labels.goose --native --quiet --filter 'labels::test_labels[3]'
must_grep M8_filter_numeric '1 passed, 0 failed, 0 skipped; 1 iterations'
run_status M8_labels_fail 1 ./goose-test run tests/feedback/labels_fail.goose --debug --json "$out/labels_fail.jsonl"
must_grep M8_labels_fail 'FAIL labels_fail::test_space[Ice%20Nova]: labels_fail.goose:2:'
must_grep M8_labels_fail "row 'Ice Nova': space row"
grep -Fq 'labels_fail::test_space[Ice%20Nova]' "$out/labels_fail.jsonl" || fail 'M8 fail JSON: missing encoded name'

# M9: list, list --rows, check, verify, summary, JSONL and JUnit counts agree.
run_status M9_counts 0 ./goose-test run tests/feedback/counts.goose --native --quiet --json "$out/counts.jsonl" --junit "$out/counts.xml"
must_grep M9_counts '4 passed, 0 failed, 0 skipped; 3 iterations; functions=2, assertions=4'
grep -Fq '{"type":"summary","backend":"native","suite":"tests/feedback/counts.goose","passed":4,"failed":0,"skipped":0,"pending":0,"approved":0,"functions":2,"iterations":3,"assertions":4,"seed":1,"scope":"suite","selected":2,"executed":2,"stale":0}' "$out/counts.jsonl" || fail 'M9 JSON summary mismatch'
must_line_count M9_json "$out/counts.jsonl" 5
grep -Fq '<testsuite tests="4" failures="0" skipped="0" pending="0" approved="0" functions="2" iterations="3" assertions="4" suite="tests/feedback/counts.goose" backend="native">' "$out/counts.xml" || fail 'M9 JUnit counts mismatch'
run_status M9_check 0 ./goose-test check tests/feedback/counts.goose
run_status M9_list 0 ./goose-test list tests/feedback/counts.goose
must_line_count M9_list "$out/M9_list.log" 2
run_status M9_rows 0 ./goose-test list tests/feedback/counts.goose --rows
must_log_lines M9_rows 4
run_status M9_verify 0 ./goose-test verify tests/feedback/counts.goose --jobs 2 --verbose --json "$out/verify.jsonl" --junit "$out/verify.xml"
must_grep M9_verify '[debug] 4 passed, 0 failed, 0 skipped; 3 iterations; functions=2, assertions=4'
must_grep M9_verify '[native] 4 passed, 0 failed, 0 skipped; 3 iterations; functions=2, assertions=4'
grep -Fq '"backend":"debug"' "$out/verify.jsonl" || fail 'M9 verify JSON missing debug label'
grep -Fq '"backend":"native"' "$out/verify.jsonl" || fail 'M9 verify JSON missing native label'
must_line_count M9_verify_json "$out/verify.jsonl" 10
file_count M9_verify_xml "$out/verify.xml" 'backend="debug"' 1
file_count M9_verify_xml "$out/verify.xml" 'backend="native"' 1
run_status M9_verify_many 0 ./goose-test verify-many tests/feedback/counts.goose tests/feedback/labels.goose --suite-jobs 2 --jobs 2 --quiet --json "$out/many.jsonl" --junit "$out/many.xml"
must_grep M9_verify_many 'aggregate: 22 passed, 0 failed, 0 skipped; 20 iterations; functions=6, assertions=22, pending=0, approved=0, suites=2'
must_line_count M9_many_json "$out/many.jsonl" 26
file_count M9_many_xml "$out/many.xml" '<testsuite ' 4
file_count M9_many_xml "$out/many.xml" '<testsuites>' 1
grep -Fq '<testsuite tests="4" failures="0" skipped="0" pending="0" approved="0" functions="2" iterations="3" assertions="4" suite="tests/feedback/counts.goose" backend="debug">' "$out/many.xml" || fail 'M9 verify-many XML missing debug suite'
grep -Fq '<testsuite tests="7" failures="0" skipped="0" pending="0" approved="0" functions="1" iterations="7" assertions="7" suite="tests/feedback/labels.goose" backend="native">' "$out/many.xml" || fail 'M9 verify-many XML missing native suite'
run_status M9_verify_many_fail 3 ./goose-test verify-many tests/feedback/counts.goose tests/feedback/helper_bad.goose --suite-jobs 2 --jobs 2 --quiet --json "$out/many_fail.jsonl" --junit "$out/many_fail.xml"
must_grep M9_verify_many_fail '[debug] FAIL tests/feedback/helper_bad.goose: suite failed before running (exit 3)'
must_grep M9_verify_many_fail '[native] FAIL tests/feedback/helper_bad.goose: suite failed before running (exit 3)'
must_grep M9_verify_many_fail '[debug] goose runtime error: helper helper at tests/feedback/helper_bad.goose:2'
must_grep M9_verify_many_fail '[native] goose runtime error: helper helper at tests/feedback/helper_bad.goose:2'
must_grep M9_verify_many_fail 'aggregate: 8 passed, 2 failed, 0 skipped; 6 iterations; functions=4, assertions=8, pending=0, approved=0, suites=2'
must_grep M9_verify_many_fail '[debug] 0 passed, 1 failed, 0 skipped; 0 iterations; functions=0, assertions=0, pending=0, approved=0, seed=1'
must_line_count M9_many_fail_json "$out/many_fail.jsonl" 14
grep -Fq '{"type":"summary","backend":"debug","suite":"tests/feedback/helper_bad.goose","passed":0,"failed":1,"skipped":0,"pending":0,"approved":0,"functions":0,"iterations":0,"assertions":0,"seed":1,"scope":"suite","selected":0,"executed":0,"stale":0}' "$out/many_fail.jsonl" || fail 'M9 verify-many fail JSON missing debug boundary'
grep -Fq '{"name":"suite error","backend":"debug","status":"fail","iterations":0,"ns":0,"message":"suite failed before running (exit 3)"}' "$out/many_fail.jsonl" || fail 'M9 verify-many fail JSON missing debug event'
file_count M9_many_fail_xml "$out/many_fail.xml" '<testsuite ' 4
file_count M9_many_fail_xml "$out/many_fail.xml" 'suite="tests/feedback/helper_bad.goose" backend="native">' 1

# M10: verify prefixes PASS lines and summaries with backend labels; reports
# retain both backends instead of overwriting the first.
run_status M10_verify 0 ./goose-test verify tests/feedback/counts.goose --jobs 2 --verbose
must_grep M10_verify '[debug] PASS counts::test_plain'
must_grep M10_verify '[native] PASS counts::test_plain'
must_grep_count M10_verify 'passed, 0 failed, 0 skipped; 3 iterations; functions=2, assertions=4' 2
must_grep M10_verify '[debug] 4 passed'
must_grep M10_verify '[native] 4 passed'

# M11, M14: check validates native link and reports helper preflight once with
# the actionable generic signature; missing symbols fail with exit 3.
run_status M11_link_check 3 ./goose-test check tests/feedback/link_fail.goose
must_grep M11_link_check 'Native compile/link failed: tests/feedback/link_fail.goose (native)'
must_grep M11_link_check 'undefined reference to `gt_missing_symbol_for_link_check'
must_grep_count M11_link_check 'Native compile/link failed' 1
run_status M11_link_list 1 ./goose-test list tests/feedback/link_fail.goose
must_grep M11_link_list "unresolved reference to 'gt_missing_symbol_for_link_check'"
must_not_grep M11_link_list 'link_fail::test_link'
run_status M14_helper_bad 3 ./goose-test check tests/feedback/helper_bad.goose
must_grep M14_helper_bad 'helper helper at tests/feedback/helper_bad.goose:2 takes Test& and calls t.check; make it generic in t: fn helper<T>(t: T&, ...)'
must_grep_count M14_helper_bad 'takes Test&' 1
run_status M14_helper_good 0 ./goose-test check tests/feedback/helper_good.goose

# M12, M17: skipped-only runs exit 4, opt-in exits, skip reasons name the env
# variable, and one game layout variable accepts newline-separated roots.
run_status M12_skip 4 ./goose-test run tests/feedback/env_gate.goose --debug --quiet --permissive
must_grep M12_skip 'SKIP env_gate::test_sample_roots: sample external root checks: set GOOSE_TEST_SAMPLE_ROOTS'
must_grep M12_skip '0 passed, 0 failed, 1 skipped; 0 iterations'
must_grep M12_skip 'UNRUN: no passing outcomes'
run_status M12_allow 0 ./goose-test run tests/feedback/env_gate.goose --debug --quiet --allow-skipped
must_grep M12_allow '0 passed, 0 failed, 1 skipped'
run_status M12_fail 1 ./goose-test run tests/feedback/env_gate.goose --debug --quiet
must_grep M12_fail 'unexpected skip'
run_status M17_roots 0 env GOOSE_TEST_SAMPLE_ROOTS=$'/tmp/sample-a\n/tmp/sample-b' ./goose-test run tests/feedback/env_gate.goose --native --quiet
must_grep M17_roots '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=1'

# M13: fixture_path/repo_root and runtime read_fixture helpers. Goose only
# accepts embed_file with a string literal (demonstrated in the docs).
run_status M13_fixtures 0 ./goose-test run tests/feedback/fixtures.goose --native --quiet
must_grep M13_fixtures '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=12'

# M15: deterministic seed in failures, minimal non-monotone and multi-variable
# counterexamples, boundary/pair/string/byte helpers.
run_status M15_properties 0 ./goose-test run tests/feedback/properties.goose --native --quiet --seed 9
must_grep M15_properties '13 passed, 0 failed, 0 skipped; 30 iterations; functions=8, assertions=32'
must_grep M15_properties 'seed=9'
run_status M15_shrink 1 ./goose-test run tests/feedback/shrink_fail.goose --native --seed 1 --quiet
must_grep M15_shrink 'FAIL shrink_fail::test_int_range[seed=1,case=0]: shrink_fail.goose:3: --seed 1 --case 0: counterexample 13, shrunk to 1 (range 0..20)'
must_grep M15_shrink 'FAIL shrink_fail::test_int_pair[seed=1,case=4]: shrink_fail.goose:4: --seed 1 --case 4: counterexample (2, 1), shrunk to (2, 1)'
must_grep M15_shrink 'FAIL shrink_fail::test_bytes: shrink_fail.goose:5: failure: --seed 1: counterexample 8 bytes, shrunk to 1 bytes: !'
must_grep M15_shrink 'FAIL shrink_fail::test_custom_shrink: shrink_fail.goose:7: failure: --seed 1: counterexample 9, shrunk to 4'
for run in 1 2; do
    rc=0
    ./goose-test run tests/feedback/shrink_fail.goose --native --seed 1 --filter test_int_range >"$out/shrink$run.log" 2>/dev/null || rc=$?
    if (( rc != 1 )); then fail "M15 deterministic run $run: exit $rc"; fi
done
if ! diff -u "$out/shrink1.log" "$out/shrink2.log" >"$out/shrink.diff"; then fail 'M15: seed/case output is not deterministic'; fi
must_grep shrink1 '--seed 1 --case 0: counterexample 13, shrunk to 1'

# Helper validation errors report the calling suite line, not framework internals.
run_status L1_locations 1 ./goose-test run tests/feedback/locations.goose --native --quiet
must_grep L1_locations 'locations.goose:5: failure: empty parameter range'
must_grep L1_locations 'locations.goose:8: failure: expected nonempty alphabet'
must_grep L1_locations 'locations.goose:11: failure: empty parameter range'
must_grep L1_locations 'locations.goose:14: failure: empty parameter range'
must_grep L1_locations 'locations.goose:17: failure: invalid case label: empty id'
must_grep L1_locations 'locations.goose:20: failure: invalid assertion expectation'
must_grep L1_locations 'locations.goose:23: failure: done_row requires a named or numeric row'
must_grep L1_locations 'locations.goose:26: failure: expected a relative fixture path'
must_grep L1_locations 'locations.goose:29: failure: cannot start or capture /definitely/not/a/binary'
must_grep L1_locations 'locations.goose:32: failure: expected empty value, got out'
must_grep L1_locations 'locations.goose:36: failure: sandbox already sets cwd'
must_grep L1_locations 'locations.goose:41: failure: duplicate case id: dup'
must_grep L1_locations '1 passed, 12 failed, 0 skipped; 1 iterations; functions=12, assertions=6'
must_not_grep L1_locations 'testing/testing.goose:'
must_not_grep L1_locations 'process/process.goose:'

# R1: runner aggregation, early-failure reports, report paths, rows and project list.
run_status R1_verify_compile 3 ./goose-test verify tests/feedback/helper_bad.goose --quiet --json "$out/vcompile.jsonl" --junit "$out/vcompile.xml"
grep -Fq '{"name":"suite error","backend":"debug","status":"fail","iterations":0,"ns":0,"message":"suite failed before running (exit 3)"}' "$out/vcompile.jsonl" || fail 'R1 verify compile JSON missing debug event'
grep -Fq '"type":"summary","backend":"debug","suite":"tests/feedback/helper_bad.goose","passed":0,"failed":1' "$out/vcompile.jsonl" || fail 'R1 verify compile JSON missing debug summary'
grep -Fq '<testcase name="suite error" classname="debug"><failure>suite failed before running (exit 3)</failure></testcase>' "$out/vcompile.xml" || fail 'R1 verify compile JUnit missing debug failure'
run_status R1_timeout_report 124 ./goose-test run tests/hostile.goose --filter test_spin --timeout 1 --json "$out/timeout.jsonl" --junit "$out/timeout.xml"
grep -Fq '{"name":"suite error","backend":"native","status":"fail","iterations":0,"ns":0,"message":"suite timed out after 1s"}' "$out/timeout.jsonl" || fail 'R1 timeout JSON missing failure event'
grep -Fq '"type":"summary","backend":"native","suite":"tests/hostile.goose","passed":0,"failed":1' "$out/timeout.jsonl" || fail 'R1 timeout JSON missing summary'
grep -Fq '<failure>suite timed out after 1s</failure>' "$out/timeout.xml" || fail 'R1 timeout JUnit missing failure'
run_status R1_verify_rc 1 ./goose-test verify tests/feedback/verify_rc.goose --quiet --json "$out/vrc.jsonl" --junit "$out/vrc.xml" --permissive
must_grep R1_verify_rc '[debug] 0 passed, 1 failed, 0 skipped'
must_grep R1_verify_rc '[native] UNRUN: no passing outcomes'
grep -Fq '"backend":"debug"' "$out/vrc.jsonl" || fail 'R1 verify rc JSON missing debug'
grep -Fq '"backend":"native"' "$out/vrc.jsonl" || fail 'R1 verify rc JSON missing native'
rm -f .cache/goose/history/tests/feedback/history_union.goose.failed
run_status R1_history_union 1 ./goose-test verify tests/feedback/history_union.goose --quiet
must_grep R1_history_union '[debug] 0 passed, 1 failed'
must_grep R1_history_union '[native] 1 passed, 0 failed'
grep -Fqx 'history_union::test_backend_split debug' .cache/goose/history/tests/feedback/history_union.goose.failed || fail 'R1 verify history lost debug failure after native pass'
run_status R1_history_many 1 ./goose-test verify-many tests/feedback/history_union.goose --quiet
grep -Fqx 'history_union::test_backend_split debug' .cache/goose/history/tests/feedback/history_union.goose.failed || fail 'R1 verify-many history lost debug failure after native pass'
run_status R1_history_replay 0 ./goose-test run tests/feedback/history_union.goose --failed --native --quiet
must_grep R1_history_replay '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=1'
grep -Fqx 'history_union::test_backend_split debug' .cache/goose/history/tests/feedback/history_union.goose.failed || fail 'native replay erased a debug failure'
run_status replay_default 1 ./goose-test run tests/feedback/history_union.goose --failed --quiet
must_grep replay_default 'debug only'
run_status R1_vm_filter 0 ./goose-test verify-many tests/feedback/counts.goose tests/feedback/labels.goose --filter test_plain --quiet
must_grep R1_vm_filter 'aggregate: 2 passed, 0 failed, 0 skipped; 0 iterations; functions=2, assertions=2, pending=0, approved=0, suites=1'
must_not_grep R1_vm_filter 'labels.goose'
run_status R1_vm_nomatch 2 ./goose-test verify-many tests/feedback/counts.goose tests/feedback/labels.goose --filter nomatch_xyz --quiet
must_grep R1_vm_nomatch 'No matching tests'
run_status R1_vm_failfast 1 ./goose-test verify-many tests/negative.goose tests/feedback/counts.goose --suite-jobs 1 --fail-fast --quiet
must_grep R1_vm_failfast 'aggregate: 0 passed, 2 failed, 0 skipped; 0 iterations; functions=2, assertions=2, pending=0, approved=0, suites=1'
must_not_grep R1_vm_failfast 'counts::'
run_status R1_vm_skip_pass 0 ./goose-test verify-many tests/feedback/env_gate.goose tests/feedback/counts.goose --suite-jobs 2 --quiet --allow-skipped
must_grep R1_vm_skip_pass 'aggregate: 8 passed, 0 failed, 2 skipped; 6 iterations; functions=6, assertions=8, pending=0, approved=0, suites=2'
run_status R1_bad_report 2 ./goose-test run tests/feedback/counts.goose --json "$out/no-such-dir/report.jsonl" --quiet
must_grep R1_bad_report 'Cannot write JSON report:'
run_status R1_bad_agg 2 ./goose-test verify-many tests/feedback/counts.goose --junit "$out/no-such-dir/report.xml" --quiet
must_grep R1_bad_agg 'Cannot write JUnit report:'
must_not_grep R1_bad_agg 'counts::'
run_status R1_rows_filter 1 ./goose-test list tests/feedback/labels.goose --rows --filter 'test_labels[absent]'
must_grep R1_rows_filter 'no rows matched'
must_not_grep R1_rows_filter 'labels::test_labels'
run_status R1_rows_case 1 ./goose-test list tests/feedback/labels.goose --rows --case 999
must_grep R1_rows_case 'no rows matched'
must_not_grep R1_rows_case 'labels::test_labels'
repo=$PWD
mkdir -p "$out/proj/tests"
printf 'fn test_dup(t: Test&) {}\nfn test_dup(t: Test&) {}\n' > "$out/proj/tests/dup.goose"
run_status R1_proj_dup 3 bash -c 'cd "$1" && exec "$2" --list' _ "$out/proj" "$repo/goose-test"
must_grep R1_proj_dup 'duplicate test: test_dup'
rm "$out/proj/tests/dup.goose"
printf 'fn test_ok(t: Test&) {}\n' > "$out/proj/tests/std.goose"
run_status R1_proj_reserved 3 bash -c 'cd "$1" && exec "$2" --list' _ "$out/proj" "$repo/goose-test"
must_grep R1_proj_reserved 'suite module name conflicts with framework package: std'
rm -rf .cache/goose/feedback-snapshot .cache/goose/history/tests/feedback/snapshot.goose.approved
mkdir -p "$out/short/tests"
printf 'import testing;\nimport process;\nfn test_short_process(t: Test&) { let _ = t.command(["/bin/true"]); }\n' > "$out/short/tests/process.goose"
printf 'import testing;\nfn test_short_testing(t: Test&) { t.check(true); }\n' > "$out/short/tests/testing.goose"
printf 'import testing;\nimport process;\nfn test_short_sibling(t: Test&) { let _ = t.command(["/bin/true"]); }\n' > "$out/short/tests/foo.goose"
for suite in process testing foo; do
    run_status "R3_short_$suite" 0 ./goose-test run "$out/short/tests/$suite.goose" --native --quiet
    must_grep "R3_short_$suite" '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=1'
done
run_status R2_preserve_return 1 ./goose-test run tests/feedback/preserve_return.goose --native --quiet
must_grep R2_preserve_return 'FAIL preserve_return::test_preserve_done_row_modified[modified]: preserve_return.goose:9:'
must_grep R2_preserve_return 'first difference at byte 0'
must_grep R2_preserve_return '1 passed, 1 failed, 0 skipped; 2 iterations; functions=2, assertions=2'
run_status R1_verify_approve 0 ./goose-test verify tests/feedback/snapshot.goose --approve --verbose
must_grep R1_verify_approve '[native] APPROVE snapshot::test_snapshot:'
must_grep R1_verify_approve '[native] 1 passed, 0 failed'
grep -Fq 'suite tests/feedback/snapshot.goose label native' .cache/goose/history/tests/feedback/snapshot.goose.approved || fail 'R1 approval log missing native entry'
if [[ $(grep -Fc 'suite tests/feedback/snapshot.goose' .cache/goose/history/tests/feedback/snapshot.goose.approved) != 1 ]]; then fail 'R1 approval log duplicated entries'; fi

printf original >.cache/goose/feedback-snapshot/first
printf native >.cache/goose/feedback-snapshot/second
run_status conflict 1 ./goose-test verify tests/feedback/approval.goose --filter agreement --approve --json "$out/conflict"
must_grep conflict 'snapshot disagreement between debug and native'
must_file_grep "$out/conflict" '"status":"fail"'
[[ $(cat .cache/goose/feedback-snapshot/first) == original ]] || fail 'published a candidate before agreement'
[[ $(cat .cache/goose/feedback-snapshot/second) == native ]] || fail 'modified a disputed snapshot'
run_status incomplete 1 ./goose-test run tests/feedback/approval.goose --filter incomplete --approve
[[ $(cat .cache/goose/feedback-snapshot/first) == original ]] || fail 'failed test approved a snapshot'
run_status duplicate_snapshot 1 ./goose-test run tests/feedback/approval.goose --filter duplicate --approve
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
run_status m1_cases 1 ./goose-test run tests/feedback/cases.goose --native --verbose
must_grep m1_cases 'PASS cases::test_two_tables[0]'
must_grep m1_cases 'FAIL cases::test_two_tables[1]'
must_grep m1_cases 'PASS cases::test_two_tables[2]'
must_grep m1_cases 'FAIL cases::test_two_tables[3]'
must_grep m1_cases '2 passed, 2 failed, 0 skipped; 4 iterations; functions=1, assertions=4'
run_status m1_case2 0 ./goose-test run tests/feedback/cases.goose --native --quiet --case 2
must_grep m1_case2 '1 passed, 0 failed, 0 skipped; 1 iterations'
run_status m1_case3 1 ./goose-test run tests/feedback/cases.goose --native --quiet --case 3
must_grep m1_case3 'FAIL cases::test_two_tables[3]: cases.goose:6: --seed 1 --case 3: row '\''3'\'': expected 0, got 1'

run_status no_list_approve 2 ./goose-test list tests/feedback/snapshot.goose --rows --approve
run_status no_check_approve 2 ./goose-test check tests/feedback/snapshot.goose --approve
# m2: snapshot approval flow; missing snapshot fails without writing, --approve
# creates/updates with visible diff and reports approvals.
rm -rf .cache/goose/feedback-snapshot .cache/goose/history/tests/feedback/snapshot.goose.*
run_status m2_missing 1 ./goose-test run tests/feedback/snapshot.goose --native --quiet --json "$out/snap_missing.jsonl"
must_grep m2_missing 'snapshot.goose:8: failure: cannot read snapshot: '
must_grep m2_missing '(expected file; actual 10 bytes new value\n) [snapshot review]'
if [[ -e .cache/goose/feedback-snapshot/snapshot.txt ]]; then fail 'm2: missing snapshot was written without --approve'; fi
run_status m2_create 0 ./goose-test run tests/feedback/snapshot.goose --native --quiet --approve --json "$out/snap_create.jsonl" --junit "$out/snap_create.xml"
must_grep m2_create 'SNAPSHOT CREATED '
grep -Fq '"approved":1' "$out/snap_create.jsonl" || fail 'm2 create JSON missing approved=1'
grep -Fq 'approved="1"' "$out/snap_create.xml" || fail 'm2 create JUnit missing approved=1'
[[ $(cat .cache/goose/feedback-snapshot/snapshot.txt) == 'new value' ]] || fail 'm2: created snapshot content mismatch'
grep -Fq 'suite tests/feedback/snapshot.goose label ' .cache/goose/history/tests/feedback/snapshot.goose.approved || fail 'm2: approval history missing suite/label'
grep -Fq '.cache/goose/feedback-snapshot/snapshot.txt' .cache/goose/history/tests/feedback/snapshot.goose.approved || fail 'm2: approval history missing snapshot path'
run_status m2_unchanged 0 ./goose-test run tests/feedback/snapshot.goose --native --quiet
must_grep m2_unchanged 'approved=0'
run_status m2_changed 1 env GT_SNAPSHOT_VALUE=$'changed value\n' ./goose-test run tests/feedback/snapshot.goose --native --quiet
must_grep m2_changed 'first difference at byte 0 (expected 10 bytes, got 14)'
[[ $(cat .cache/goose/feedback-snapshot/snapshot.txt) == 'new value' ]] || fail 'm2: snapshot overwritten without --approve'
run_status m2_update 0 env GT_SNAPSHOT_VALUE=$'changed value\n' ./goose-test run tests/feedback/snapshot.goose --native --quiet --approve
must_grep m2_update 'SNAPSHOT UPDATED '
must_grep m2_update 'first difference at byte 0 (expected 10 bytes, got 14)'
[[ $(cat .cache/goose/feedback-snapshot/snapshot.txt) == 'changed value' ]] || fail 'm2: approved snapshot content mismatch'
must_grep_count m2_update 'SNAPSHOT UPDATED' 1

# m4: approved early row exit; bare return still fails and names the row.
run_status m4_done_row 1 ./goose-test run tests/feedback/done_row.goose --native --verbose
must_grep m4_done_row 'PASS done_row::test_early[has%20space]'
must_grep m4_done_row "FAIL done_row::test_bare: incomplete callback: bare return escaped row 'early exit'; use t.done_row() or t.omit(Omit.Skip, reason)"
run_status nested 0 ./goose-test verify tests/feedback/done_row.goose --filter nested --strict --verbose
must_grep_count nested '1 passed, 0 failed' 2
must_grep m4_done_row '2 passed, 1 failed, 0 skipped'
run_status m4_early 0 ./goose-test run tests/feedback/done_row.goose --native --quiet --filter test_early
must_grep m4_early '1 passed, 0 failed, 0 skipped'

# m5, m6: benchmark fixtures compile, benchmark tool exists, verify-many and
# quiet aggregate reporting are covered above.
run_status m5_rows 0 ./goose-test check bench/rows.goose
run_status m5_split 0 ./goose-test check bench/split.goose
if [[ ! -x tools/benchmark.sh ]]; then fail 'm6: tools/benchmark.sh is not executable'; fi
must_file_grep README.md 'make bench'
must_file_grep docs/plan.md 'tools/benchmark.sh'

run_status strict_pending 1 ./goose-test verify tests/feedback/policy.goose --strict --jobs 2
must_grep_count strict_pending '1 passed, 5 failed, 0 skipped' 2
must_grep_count strict_pending 'unexpected pending' 10
run_status normal_pending 0 ./goose-test verify tests/feedback/policy.goose --permissive --verbose
must_grep_count normal_pending 'pending=5' 2

# m7: pending/xfail are separate outcomes and never counted as passed.
run_status m7_pending 4 ./goose-test run tests/feedback/pending.goose --debug --quiet --json "$out/pending.jsonl" --junit "$out/pending.xml" --permissive
must_grep m7_pending 'PENDING pending::test_pending: not ready'
must_grep m7_pending 'PENDING pending::test_xfail: pending: known bug (pending.goose:4: failure: expected 2, got 3)'
must_grep m7_pending '0 passed, 0 failed, 0 skipped; 0 iterations; functions=2, assertions=1, pending=2'
grep -Fq '"status":"pending"' "$out/pending.jsonl" || fail 'm7 JSON missing pending status'
grep -Fq '<testsuite tests="2" failures="0" skipped="2" pending="2"' "$out/pending.xml" || fail 'm7 JUnit skipped count must include pending'
grep -Fq '<skipped type="pending" message="not ready"/>' "$out/pending.xml" || fail 'm7 JUnit missing pending status'
if grep -Fq '"status":"pass"' "$out/pending.jsonl"; then fail 'm7 pending was counted as pass'; fi
run_status m7_allow 0 ./goose-test run tests/feedback/pending.goose --debug --quiet --allow-skipped
run_status m7_fail 1 ./goose-test run tests/feedback/pending.goose --debug --quiet
must_grep m7_fail 'unexpected pending'
run_status m7_xpass 1 ./goose-test run tests/feedback/xpass.goose --debug --quiet
must_grep m7_xpass 'unexpected pass (XPASS): should fail'
run_status xfail_edges 4 ./goose-test run tests/feedback/xfail_edges.goose --native --quiet --json "$out/xfail_edges.jsonl" --junit "$out/xfail_edges.xml" --permissive
must_grep xfail_edges 'SKIP xfail_edges::test_xf_skip: skip inside'
must_grep xfail_edges 'PENDING xfail_edges::test_xf_pending: pending inside'
must_grep xfail_edges 'SKIP xfail_edges::test_xf_row_skip[r]: skip inside'
must_grep xfail_edges 'PENDING xfail_edges::test_xf_nested: pending: inner ('
must_grep xfail_edges '0 passed, 0 failed, 2 skipped; 1 iterations; functions=4, assertions=1, pending=2'
grep -Fq '<testsuite tests="4" failures="0" skipped="4" pending="2"' "$out/xfail_edges.xml" || fail 'xfail_edges JUnit skipped count'
grep -Fq '<testcase name="xfail_edges::test_xf_skip" classname="native"><skipped type="skip" message="skip inside"/></testcase>' "$out/xfail_edges.xml" || fail 'xfail_edges emitted a duplicate skipped element'
grep -Fq '<testcase name="xfail_edges::test_xf_pending" classname="native"><skipped type="pending" message="pending inside"/></testcase>' "$out/xfail_edges.xml" || fail 'xfail_edges did not keep pending'
must_line_count xfail_edges_json "$out/xfail_edges.jsonl" 5
run_status bare_second 1 ./goose-test run tests/feedback/row_edges.goose --native --quiet --filter bare_second
must_grep bare_second "incomplete callback: bare return escaped row 'second'; use t.done_row() or t.omit(Omit.Skip, reason)"
must_not_grep bare_second 'firstsecond'
run_status bare_numeric 1 ./goose-test run tests/feedback/row_edges.goose --native --quiet --filter bare_numeric
must_grep bare_numeric "incomplete callback: bare return escaped row '1'; use t.done_row() or t.omit(Omit.Skip, reason)"
must_not_grep bare_numeric "escaped row '01'"
run_status expect_skip 0 ./goose-test run tests/feedback/expect_skip.goose --native --quiet --allow-skipped
must_grep expect_skip '2 passed, 0 failed, 1 skipped; 4 iterations; functions=2, assertions=2, pending=1'
must_not_grep expect_skip 'expected 2 assertions'
run_status timing 1 ./goose-test run tests/feedback/timing.goose --native --timings --quiet
row_ns=$(sed -n 's/^timing::test_timing\[seed=1,case=1\]: \([0-9][0-9]*\) ns$/\1/p' "$out/timing.log" | head -1)
if [[ -z $row_ns || $row_ns -ge 80000000 ]]; then fail "timing: generated row reported $row_ns ns"; fi
run_status m7_project_skip 4 ./goose-test run tests/feedback/legacy_mode.goose --native --quiet --permissive
must_grep m7_project_skip 'SKIP legacy_mode::test_legacy_mode: legacy mode; set GOOSE_TEST_LEGACY_MODE=1'
run_status m7_project_pending 4 env GOOSE_TEST_LEGACY_MODE=1 ./goose-test run tests/feedback/legacy_mode.goose --native --quiet --permissive
must_grep m7_project_pending 'PENDING legacy_mode::test_legacy_mode: pending: legacy expectation: current produces 3 (legacy_mode.goose:9: failure: expected 2, got 3)'
must_grep m7_project_pending '0 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=1, pending=1'
run_status m7_project_allow 0 env GOOSE_TEST_LEGACY_MODE=1 ./goose-test run tests/feedback/legacy_mode.goose --native --quiet --allow-skipped
must_grep m7_project_allow '0 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=1, pending=1'

run_status reduced 1 ./goose-test verify tests/feedback/reduced.goose --strict
must_grep_count reduced '2 passed, 6 failed' 2
for message in 'incomplete callback' 'invalid case label: empty id' 'cannot write fixture' 'expected nonzero status and diagnostic' 'no assertions' 'empty parameter range'; do
    must_grep_count reduced "$message" 2
done
cat >"$out/bad_site.goose" <<'GOOSE'
import testing;
fn test_bad(t: Test&) { let _ = t.temp_dir("dir", Scratch.Shared, "root"); }
GOOSE
run_status bad_site 3 ./goose-test check "$out/bad_site.goose"
must_grep bad_site 'Site'

run_status api 0 ./goose-test verify tests/feedback/api.goose --strict --verbose
must_grep_count api '3 passed, 0 failed' 2
run_status api_fail 1 ./goose-test verify tests/feedback/api_fail.goose --json "$out/api_fail.jsonl"
must_grep_count api_fail '0 passed, 12 failed' 2
file_count api_check "$out/api_fail.jsonl" '"check":"check"' 10
file_count api_equal "$out/api_fail.jsonl" '"check":"equal"' 6
for check in is_sorted is_unique require_some items_equal; do
    file_count "api_$check" "$out/api_fail.jsonl" "\"check\":\"$check\"" 2
done
must_grep_count api_fail 'duplicate at indices 0 and 2: 1' 2
must_grep_count api_fail 'missing occurrence at expected index 1' 2
must_grep_count api_fail 'expected present reference [required]' 2
run_status helper_sandbox 3 ./goose-test check tests/feedback/helper_sandbox.goose
must_grep helper_sandbox 'takes Test& and calls ctx.temp_dir; make it generic in ctx'

if (( failures > 0 )); then
    echo "feedback: $failures check(s) failed" >&2
    exit 1
fi
echo 'feedback: all migration feedback checks passed'
