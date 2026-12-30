#!/usr/bin/env bash
# Regression checks for whole-project discovery, naming and config review findings.
set -euo pipefail
runner=$PWD/goose-test
mkdir -p .cache/goose
out=$(mktemp -d "$PWD/.cache/goose/projreview-XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
proj=$out/proj
mkdir -p "$proj/tests"
cd "$proj"
cat >tests/ok.test.goose <<'SUITE'
import testing;
fn ok(t: Test&) { t.check(true); }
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

# Baseline listing uses full-path raw names and prints path > test in reports.
expect base_list 0 "$runner" --list --format json
must_grep base_list '"name":"tests/ok::ok","suite":"tests/ok.test.goose"'
expect base_text 0 "$runner" --list
test "$(wc -l <"$out/base_text.log")" = 1
must_grep base_text 'tests/ok::ok'
expect base_run 0 "$runner" tests/ok::ok --verbose
must_grep base_run 'PASS tests/ok > ok'
if LC_NUMERIC=fr_FR.UTF-8 bash -c '[[ $EPOCHREALTIME == *,* ]]' 2>/dev/null; then
    expect locale_numeric 0 env LC_NUMERIC=fr_FR.UTF-8 "$runner" run tests/ok.test.goose --native --quiet
fi
expect short_selector 2 "$runner" ok --debug --quiet
must_grep short_selector 'use full path suite::test instead of a short selector'

# Discovery is recursive and does not depend on a path= setting. Two files with
# the same basename in different folders get distinct path namespaces.
mkdir -p gems other
cat >gems/parse.test.goose <<'SUITE'
fn handles_empty(t: Test&) { t.check(true); }
SUITE
cat >other/parse.test.goose <<'SUITE'
fn handles_empty(t: Test&) { t.check(true); }
SUITE
expect nested_list 0 "$runner" --list
must_grep nested_list 'gems/parse::handles_empty'
must_grep nested_list 'other/parse::handles_empty'
expect nested_run 0 "$runner" 'gems/parse::handles_empty' --debug --quiet
rm -rf gems other
mkdir -p .venv node_modules __pycache__
for dir in .venv node_modules __pycache__; do
    printf 'fn hidden(t: Test&) { t.check(false); }\n' >"$dir/hidden.test.goose"
done
expect ignored_dirs 0 "$runner" --list
must_not_grep ignored_dirs 'hidden.test.goose'
rm -rf .venv node_modules __pycache__
if command -v git >/dev/null 2>&1; then
    git init -q
    printf '.venv\nignored/\n' >.gitignore
    mkdir -p ignored
    printf 'fn hidden(t: Test&) { t.check(false); }\n' >ignored/hidden.test.goose
    expect git_ignored 0 "$runner" --list
    must_not_grep git_ignored 'ignored/hidden.test.goose'
    rm -rf .git .gitignore ignored
fi

# A dot in the test filename stem is rejected.
printf 'fn ok(t: Test&) { t.check(true); }\n' >tests/bad.name.test.goose
expect dot_stem 2 "$runner" --list
must_grep dot_stem 'dot in stem of tests/bad.name.test.goose'
rm tests/bad.name.test.goose

# H1: broken, empty, unparsable and zero-test files fail loudly; broken
# symlinks name the path.
printf '' >tests/empty.test.goose
expect empty_file 3 "$runner" --list
must_grep empty_file 'tests/empty.test.goose: no tests in .test.goose file'
rm tests/empty.test.goose
printf 'this is {{{ not goose $$$\n' >tests/garbage.test.goose
expect garbage_file 3 "$runner" --list
must_grep garbage_file 'tests/garbage.test.goose'
rm tests/garbage.test.goose
printf 'import testing;\nfn bad(t: Test&) {\n    let s = "unterminated;\n' >tests/unterminated.test.goose
expect unterminated_file 3 "$runner" --list
must_grep unterminated_file 'tests/unterminated.test.goose'
rm tests/unterminated.test.goose
printf 'import testing;\n}\nfn late(t: Test&) { t.check(true); }\n' >tests/extra.test.goose
expect extra_brace 3 "$runner" --list
must_grep extra_brace 'tests/extra.test.goose'
rm tests/extra.test.goose
printf '// helper only\n' >tests/helper.test.goose
expect helper_only 3 "$runner" --list
must_grep helper_only 'tests/helper.test.goose: no tests in .test.goose file'
rm tests/helper.test.goose
printf 'fn helper() { }\nfn ok(t: Test&) { t.check(true); }\n' >tests/with_helper.test.goose
expect test_file_helper 3 "$runner" --list
must_grep test_file_helper 'tests/with_helper.test.goose:1: helper helper is not allowed in a .test.goose file'
rm tests/with_helper.test.goose
printf 'fn test_old() { }\n' >tests/old_plain.goose
expect plain_test_fn 3 "$runner" --list
must_grep plain_test_fn 'tests/old_plain.goose:1: test functions belong in *.test.goose files; use fn old(t: Test&) in old.test.goose instead of fn test_old in a .goose file'
rm tests/old_plain.goose
# Production modules and test-domain objects may use runner-like field names;
# extern blocks keep their braces. Only t/test member access is guarded.
mkdir -p src
cat >src/app.goose <<'APP'
extern "libc.so.6" { fn abs(x: i64) -> i64; }
struct Report { rows: i64, failed: bool, skipped: bool }
fn check(r: Report&) { if r.failed && !r.skipped { r.rows++; } }
APP
expect plain_domain 0 "$runner" --list
must_grep plain_domain 'tests/ok::ok'
rm -rf src
cat >tests/domain.test.goose <<'SUITE'
import testing;
struct Report { rows: i64 }
fn domain(t: Test&) { var r = Report { rows: 2 }; t.equal(r.rows, 2); }
SUITE
expect domain_fields 0 "$runner" run tests/domain.test.goose --native --quiet
rm tests/domain.test.goose
printf 'fn x(t: Test&) { t.named("a") {}; }\n' >tests/oldform.test.goose
expect old_form 3 "$runner" --list
must_grep old_form 'use t.it instead of t.named'
rm tests/oldform.test.goose
ln -s missing-target.goose tests/broken.test.goose
expect broken_link 3 "$runner" --list
must_grep broken_link 'broken suite symlink: tests/broken.test.goose'
rm tests/broken.test.goose

# H1: exact selectors still avoid opening unrelated suites.
printf 'fn invalid() {}\n' >tests/old.test.goose
expect exact_skip 0 "$runner" tests/ok::ok --debug --quiet
expect full_invalid 3 "$runner" --list --format json
must_grep full_invalid 'tests/old.test.goose'
rm tests/old.test.goose

# H1: near-miss names in plain .goose files fail loudly instead of becoming
# hidden tests or silently ignored helpers. Non-test-looking helpers stay legal.
for pair in 'Test_caps|Test_caps looks like a test' 'testX|testX looks like a test' '_test_under|_test_under looks like a test'; do
    fname=${pair%%|*}; msg=${pair#*|}
    printf 'fn %s(t: Test&) {}\n' "$fname" >tests/near.goose
    expect "near_${fname}" 3 "$runner" --list
    must_grep "near_${fname}" "$msg"
    rm tests/near.goose
done
printf 'fn testing_helper(t: Test&) {}\n' >tests/near.goose
expect near_ok 0 "$runner" --list
must_not_grep near_ok 'testing_helper looks like a test'
rm tests/near.goose

# M7: framework/import collisions and namespaced tests are rejected clearly.
printf 'import testing;\nfn ok(t: Test&) { t.check(true); }\n' >tests/dictionary.test.goose
expect reserved_dict 3 "$runner" --list
must_grep reserved_dict 'suite module name conflicts with framework package: dictionary'
rm tests/dictionary.test.goose
cat >tests/math.test.goose <<'SUITE'
import testing;
import math;
fn ok(t: Test&) { t.check(true); }
SUITE
expect import_conflict 3 "$runner" --list
must_grep import_conflict 'suite module name conflicts with framework package: math'
rm tests/math.test.goose
cat >tests/ns.test.goose <<'SUITE'
namespace helpers;
fn ns(t: Test&) { t.check(true); }
SUITE
expect namespace 3 "$runner" --list
must_grep namespace 'namespace declarations are not supported in test files'
rm tests/ns.test.goose
cat >tests/nsfn.test.goose <<'SUITE'
fn helpers::ns(t: Test&) { t.check(true); }
SUITE
expect namespaced_fn 3 "$runner" --list
must_grep namespaced_fn 'namespaced test functions are not supported'
rm tests/nsfn.test.goose

# M9: profile settings win over base regardless of line order, unselected
# profiles are validated, and path= is rejected with the replacement.
mkdir -p tests2
cat >tests2/other.test.goose <<'SUITE'
import testing;
fn other(t: Test&) { t.check(true); }
SUITE
printf 'profile.ci.backend=debug\nbackend=native\n' >goose-test.conf
expect profile_wins 0 "$runner" tests/ok::ok --profile ci --verbose
must_grep profile_wins '[debug] PASS tests/ok > ok'
expect base_native 0 "$runner" tests/ok::ok --verbose
must_grep base_native '[native] PASS tests/ok > ok'
expect whole_project 0 "$runner" --list
must_grep whole_project 'tests/ok::ok'
must_grep whole_project 'tests2/other::other'
printf 'path=tests2\nprofile.ci.path=tests\n' >goose-test.conf
expect path_default 2 "$runner" --list
must_grep path_default 'path= is no longer supported; test files are discovered as *.test.goose anywhere in the project'
expect path_profile 2 "$runner" --list --profile ci
must_grep path_profile 'path= is no longer supported; test files are discovered as *.test.goose anywhere in the project'
printf 'profile.other.unknown=1\n' >goose-test.conf
expect profile_key_invalid 2 "$runner" --list
must_grep profile_key_invalid 'goose-test.conf:1: unknown setting: profile.other.unknown'
printf 'profile.ci.backend=debug\n' >goose-test.conf
expect unknown_profile 2 "$runner" --list --profile nope
must_grep unknown_profile 'unknown profile nope'

# M11: BOM, CRLF, whitespace, comments and spaced equals stay accepted.
printf '\357\273\277backend = native  # inline comment\r\n  # indented comment\r\nbinary.app = /bin/true\r\n' >goose-test.conf
expect config_tolerant 0 "$runner" --list
must_grep config_tolerant 'tests/ok::ok'
printf '# comment\nbackend=bogus\n' >goose-test.conf
expect config_line_error 2 "$runner" --list
must_grep config_line_error 'goose-test.conf:2: expected native, debug or both: backend'
printf 'not a setting\n' >goose-test.conf
expect config_missing_eq 2 "$runner" --list
must_grep config_missing_eq 'goose-test.conf:1: expected key=value'
for bad in 'path=' 'path=/tmp' 'path=tests.with.dot'; do
    printf '%s\n' "$bad" >goose-test.conf
    expect config_bad_path 2 "$runner" --list
    must_grep config_bad_path 'goose-test.conf:1: path= is no longer supported'
done
rm goose-test.conf

# M13: list validates selection and run-only options; conflicting output flags
# fail. Whole-project discovery scans each file once, including process mode.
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
expect run_quiet_verbose 2 "$runner" tests/ok::ok --quiet --verbose
must_grep run_quiet_verbose 'conflicting runner options'
expect duplicate_list 0 "$runner" --list
test "$(wc -l <"$out/duplicate_list.log")" = 2
expect duplicate_process 0 "$runner" --isolation process --quiet
must_grep duplicate_process 'aggregate: 2 passed, 0 failed'
must_grep duplicate_process 'functions=2, assertions=2'

# M13: project --list still accepts --failed selectors and profiles.
mkdir -p .cache/goose/history/tests
printf '\ntests/ok::ok native\n' >.cache/goose/history/tests/ok.test.goose.failed
expect failed_list 0 "$runner" --failed --list
test "$(wc -l <"$out/failed_list.log")" = 1
must_grep failed_list 'tests/ok::ok'

# M4: a complete unfiltered run prunes stale history from renamed tests.
mkdir -p "$out/hist/tests"
cd "$out/hist"
cat >tests/ren.test.goose <<'SUITE'
import testing;
fn r(t: Test&) {
    for label in ["old"] { t.it(label) { t.equal(1, 2); }; }
}
SUITE
expect hist_fail 1 "$runner" run tests/ren.test.goose --native --quiet
must_grep hist_fail 'tests/ren > r > old'
cat >tests/ren.test.goose <<'SUITE'
import testing;
fn r(t: Test&) {
    for label in ["new"] { t.it(label) { t.equal(1, 1); }; }
}
SUITE
expect hist_stale 1 "$runner" run tests/ren.test.goose --failed --native --quiet
must_grep hist_stale 'stale selection'
expect hist_full_pass 0 "$runner" run tests/ren.test.goose --native --quiet
if grep -q 'tests/ren::r\[old\]' .cache/goose/history/tests/ren.test.goose.failed; then
    echo 'project_review: hist_prune: stale history survived full run' >&2; exit 1
fi
expect hist_cleared 2 "$runner" run tests/ren.test.goose --failed --native --quiet
must_grep hist_cleared 'No recorded failures'

# M4: filtered runs and explicit seeds do not prune other history.
cat >tests/ren.test.goose <<'SUITE'
import testing;
fn a(t: Test&) { t.equal(1, 2); }
fn b(t: Test&) { t.equal(3, 4); }
SUITE
expect hist_two_fail 1 "$runner" run tests/ren.test.goose --native --quiet
cat >tests/ren.test.goose <<'SUITE'
import testing;
fn a(t: Test&) { t.equal(1, 1); }
fn b(t: Test&) { t.equal(3, 4); }
SUITE
expect hist_filtered 0 "$runner" run tests/ren.test.goose --native --filter 'tests/ren::a' --quiet
grep -q 'tests/ren::b native' .cache/goose/history/tests/ren.test.goose.failed || { echo 'project_review: filtered run pruned tests/ren::b' >&2; exit 1; }

cd "$proj"
echo 'project_review: all checks passed'
