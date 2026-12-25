#!/usr/bin/env bash
# Regression checks for project discovery, config and listing review findings.
set -euo pipefail
runner=$PWD/goose-test
mkdir -p .cache/goose
out=$(mktemp -d "$PWD/.cache/goose/projreview-XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
proj=$out/proj
mkdir -p "$proj/tests"
cd "$proj"
cat >tests/ok.goose <<'SUITE'
import testing;
fn test_ok(t: Test&) { t.check(true); }
SUITE

expect() {
    local label=$1 want=$2; shift 2
    local rc=0 log="$out/$label.log"
    "$@" >"$log" 2>&1 || rc=$?
    if (( rc != want )); then
        cat "$log" >&2
        echo "project_review: $label: expected exit $want, got $rc" >&2
        exit 1
    fi
}
must_grep() {
    grep -Fq -- "$2" "$out/$1.log" || { cat "$out/$1.log" >&2; echo "project_review: $1: missing [$2]" >&2; exit 1; }
}
must_not_grep() {
    if grep -Fq -- "$2" "$out/$1.log"; then cat "$out/$1.log" >&2; echo "project_review: $1: unexpected [$2]" >&2; exit 1; fi
}

# Baseline listing.
expect base_list 0 "$runner" --list --format json
must_grep base_list '"name":"ok::test_ok","suite":"tests/ok.goose"'
expect base_text 0 "$runner" --list
test "$(wc -l <"$out/base_text.log")" = 1

# H1: broken, empty, unparsable and zero-test files fail loudly; broken
# symlinks name the path.
printf '' >tests/empty.goose
expect empty_file 3 "$runner" --list
must_grep empty_file 'tests/empty.goose: no test_ functions'
rm tests/empty.goose
printf 'this is {{{ not goose $$$\n' >tests/garbage.goose
expect garbage_file 3 "$runner" --list
must_grep garbage_file 'tests/garbage.goose'
rm tests/garbage.goose
printf 'import testing;\nfn test_bad(t: Test&) {\n    let s = "unterminated;\n' >tests/unterminated.goose
expect unterminated_file 3 "$runner" --list
must_grep unterminated_file 'tests/unterminated.goose'
rm tests/unterminated.goose
printf 'import testing;\n}\nfn test_late(t: Test&) { t.check(true); }\n' >tests/extra.goose
expect extra_brace 3 "$runner" --list
must_grep extra_brace 'tests/extra.goose'
rm tests/extra.goose
printf '// helper only\n' >tests/helper.goose
expect helper_only 3 "$runner" --list
must_grep helper_only 'tests/helper.goose: no test_ functions'
rm tests/helper.goose
ln -s missing-target.goose tests/broken.goose
expect broken_link 3 "$runner" --list
must_grep broken_link 'broken suite symlink: tests/broken.goose'
rm tests/broken.goose

# H1: exact selectors still avoid opening unrelated suites.
printf 'import testing;\nfn test_invalid() {}\n' >tests/old.goose
expect exact_skip 0 "$runner" ok::test_ok --debug --quiet
expect full_invalid 3 "$runner" --list --format json
must_grep full_invalid 'tests/old.goose'
rm tests/old.goose

# H1: near-miss Test&-taking functions emit a warning and still run tests.
cat >tests/ok.goose <<'SUITE'
import testing;
fn Test_caps(t: Test&) {}
fn testX(t: Test&) {}
fn _test_under(t: Test&) {}
fn testing_helper(t: Test&) {}
fn test_ok(t: Test&) { t.check(true); }
SUITE
expect near_miss 0 "$runner" --list
must_grep near_miss 'goose-test: warning: tests/ok.goose:2: Test_caps looks like a test'
must_grep near_miss 'goose-test: warning: tests/ok.goose:3: testX looks like a test'
must_grep near_miss 'goose-test: warning: tests/ok.goose:4: _test_under looks like a test'
must_not_grep near_miss 'testing_helper looks like a test'
cat >tests/ok.goose <<'SUITE'
import testing;
fn test_ok(t: Test&) { t.check(true); }
SUITE

# M7: framework/import collisions and namespaced tests are rejected clearly.
printf 'import testing;\nfn test_dictionary(t: Test&) { t.check(true); }\n' >tests/dictionary.goose
expect reserved_dict 3 "$runner" --list
must_grep reserved_dict 'suite module name conflicts with framework package: dictionary'
rm tests/dictionary.goose
cat >tests/math.goose <<'SUITE'
import testing;
import math;
fn test_math(t: Test&) { t.check(true); }
SUITE
expect import_conflict 3 "$runner" --list
must_grep import_conflict 'suite module name conflicts with imported package: math'
rm tests/math.goose
cat >tests/ns.goose <<'SUITE'
namespace helpers;
fn test_ns(t: Test&) { t.check(true); }
SUITE
expect namespace 3 "$runner" --list
must_grep namespace 'tests/ns.goose: namespace declarations are not supported in test suites'
rm tests/ns.goose
cat >tests/nsfn.goose <<'SUITE'
fn helpers::test_ns(t: Test&) { t.check(true); }
SUITE
expect namespaced_fn 3 "$runner" --list
must_grep namespaced_fn 'tests/nsfn.goose: namespaced test functions are not supported'
rm tests/nsfn.goose

# M9: profile settings win over base regardless of line order, profile paths
# replace base paths, and unselected profiles are validated.
mkdir -p tests2
cat >tests2/other.goose <<'SUITE'
import testing;
fn test_other(t: Test&) { t.check(true); }
SUITE
printf 'profile.ci.backend=debug\nbackend=native\n' >goose-test.conf
expect profile_wins 0 "$runner" ok --profile ci --verbose
must_grep profile_wins '[debug] PASS ok::test_ok'
expect base_native 0 "$runner" ok --verbose
must_grep base_native '[native] PASS ok::test_ok'
printf 'path=tests2\nprofile.ci.path=tests\n' >goose-test.conf
expect path_default 0 "$runner" --list
must_grep path_default 'other::test_other'
must_not_grep path_default 'ok::test_ok'
expect path_profile 0 "$runner" --list --profile ci
must_grep path_profile 'ok::test_ok'
must_not_grep path_profile 'other::test_other'
printf 'profile.other.unknown=1\n' >goose-test.conf
expect profile_key_invalid 2 "$runner" --list
must_grep profile_key_invalid 'goose-test.conf:1: unknown setting: profile.other.unknown'
printf 'profile.ci.backend=debug\n' >goose-test.conf
expect unknown_profile 2 "$runner" --list --profile nope
must_grep unknown_profile 'unknown profile nope'

# M11: BOM, CRLF, whitespace, comments, spaced equals and path normalization.
printf '\357\273\277path = ./tests/  # inline comment\r\nbackend = native\r\n  # indented comment\r\nbinary.app = /bin/true\r\n' >goose-test.conf
expect config_tolerant 0 "$runner" --list
must_grep config_tolerant 'ok::test_ok'
printf '# comment\nbackend=bogus\n' >goose-test.conf
expect config_line_error 2 "$runner" --list
must_grep config_line_error 'goose-test.conf:2: expected native, debug or both: backend'
printf 'not a setting\n' >goose-test.conf
expect config_missing_eq 2 "$runner" --list
must_grep config_missing_eq 'goose-test.conf:1: expected key=value'
printf 'path=\n' >goose-test.conf
expect config_empty_path 2 "$runner" --list
must_grep config_empty_path 'goose-test.conf:1: empty tests directory: path'
printf 'path=/tmp\n' >goose-test.conf
expect config_absolute_path 2 "$runner" --list
must_grep config_absolute_path 'goose-test.conf:1: tests directory must be relative: /tmp'
printf 'path=tests.with.dot\n' >goose-test.conf
expect config_dot_path 2 "$runner" --list
must_grep config_dot_path 'goose-test.conf:1: invalid tests directory: tests.with.dot'
rm goose-test.conf

# M13: list validates selection and run-only options; conflicting output flags
# fail; duplicate paths are deduplicated for list and process isolation.
expect list_seed 2 "$runner" --list --seed abc
must_grep list_seed 'Invalid value for --seed'
expect list_seed_neg 2 "$runner" --list --seed -1
must_grep list_seed_neg 'Invalid value for --seed'
expect list_case 2 "$runner" --list --case abc
must_grep list_case 'Invalid value for --case'
expect list_json 2 "$runner" --list --json report.jsonl
must_grep list_json 'cannot be used with --list'
expect list_junit 2 "$runner" --list --junit report.xml
must_grep list_junit 'cannot be used with --list'
expect list_json_stdout 2 "$runner" --list --json -
must_grep list_json_stdout 'cannot be used with --list'
expect list_quiet_verbose 2 "$runner" --list --quiet --verbose
must_grep list_quiet_verbose 'conflicting runner options'
expect list_run_only 2 "$runner" --list --timings --allow-skipped --fail-fast --keep-failed
must_grep list_run_only 'cannot be used with --list'
expect run_quiet_verbose 2 "$runner" ok --quiet --verbose
must_grep run_quiet_verbose 'conflicting runner options'
printf 'path=tests\npath=tests\n' >goose-test.conf
expect duplicate_list 0 "$runner" --list
test "$(wc -l <"$out/duplicate_list.log")" = 1
expect duplicate_process 0 "$runner" --isolation process --quiet
must_grep duplicate_process 'aggregate: 1 passed, 0 failed'
must_grep duplicate_process 'functions=1, assertions=1'
rm goose-test.conf

# M13: project --list still accepts --failed selectors and profiles.
printf '\nok::test_ok native\n' >.cache/goose/history/tests/ok.goose.failed
expect failed_list 0 "$runner" --failed --list
test "$(wc -l <"$out/failed_list.log")" = 1
must_grep failed_list 'ok::test_ok'

# M4: a complete unfiltered run prunes stale history from renamed tests.
mkdir -p "$out/hist/tests"
cd "$out/hist"
cat >tests/ren.goose <<'SUITE'
import testing;
fn test_r(t: Test&) {
    for label in ["old"] { t.named(label) { t.equal(1, 2); }; }
}
SUITE
expect hist_fail 1 "$runner" run tests/ren.goose --native --quiet
must_grep hist_fail 'ren::test_r[old]'
cat >tests/ren.goose <<'SUITE'
import testing;
fn test_r(t: Test&) {
    for label in ["new"] { t.named(label) { t.equal(1, 1); }; }
}
SUITE
expect hist_stale 1 "$runner" run tests/ren.goose --failed --native --quiet
must_grep hist_stale 'stale selection'
expect hist_full_pass 0 "$runner" run tests/ren.goose --native --quiet
if grep -q 'test_r\[old\]' .cache/goose/history/tests/ren.goose.failed; then
    echo 'project_review: hist_prune: stale history survived full run' >&2; exit 1
fi
expect hist_cleared 2 "$runner" run tests/ren.goose --failed --native --quiet
must_grep hist_cleared 'No recorded failures'

# M4: filtered runs and explicit seeds do not prune other history.
cat >tests/ren.goose <<'SUITE'
import testing;
fn test_a(t: Test&) { t.equal(1, 2); }
fn test_b(t: Test&) { t.equal(3, 4); }
SUITE
expect hist_two_fail 1 "$runner" run tests/ren.goose --native --quiet
cat >tests/ren.goose <<'SUITE'
import testing;
fn test_a(t: Test&) { t.equal(1, 1); }
fn test_b(t: Test&) { t.equal(3, 4); }
SUITE
expect hist_filtered 0 "$runner" run tests/ren.goose --native --filter test_a --quiet
grep -q 'ren::test_b native' .cache/goose/history/tests/ren.goose.failed || { echo 'project_review: filtered run pruned test_b' >&2; exit 1; }

cd "$proj"
echo 'project_review: all checks passed'
