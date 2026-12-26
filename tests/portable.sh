#!/usr/bin/env bash
set -euo pipefail
runner=$PWD/goose-test
mkdir -p .cache/goose
project=$(mktemp -d .cache/goose/project-XXXXXXXX)
trap 'rm -rf "$project"' EXIT
mkdir -p "$project/tests/fixtures"
(
cd "$project"
printf original >tests/fixtures/input
cat >tests/basic.test.goose <<'GOOSE'
import testing;
import process;
fn numbers(t: Test&) {
    t.each([1, 2, 3]) { n => t.equal(n + n, n * 2); };
    t.each(["zero", "one"]) { text => t.check(text.len > 0); };
}
fn files(t: Test&) {
    let path = t.fixture("a/b.txt", "data");
    t.file_bytes_equal(path, "data");
    t.check(is_dir(t.temp_dir("out/nested")));
    t.equal(t.read_fixture("fixtures/input"), "original");
}
fn cli(t: Test&) {
    let _, out, _ = t.command([t.binary("echo"), "ok"]);
    t.equal(out, "ok\n");
}
GOOSE
export GOOSE_TEST_BINARY_echo=/bin/echo
"$runner" verify tests/basic.test.goose --strict >log
grep -q '^\[debug+native\] 7 passed, 0 failed' log
test "$(wc -l <log)" = 1
)
(
cd "$project"
cat >tests/bad.test.goose <<'GOOSE'
import testing;
fn wrong(t: Test&) {
    t.equal(17, 18);
}
GOOSE
if "$runner" run tests/bad.test.goose >log; then exit 1; fi
grep -Fq 't.equal(17, 18);' log
)
(
cd "$project"
cat >tests/plain.test.goose <<'GOOSE'
import testing;
fn one(t: Test&) { t.equal(1, 1); }
fn one_more(t: Test&) { t.equal(2, 2); }
GOOSE
bin=$("$runner" build tests/plain.test.goose)
"$bin" --list --format json >manifest
grep -Fq '"version":1' manifest
grep -Fq '"name":"tests/plain::one"' manifest
grep -Fq '"name":"tests/plain::one_more"' manifest
"$bin" --exact tests/plain::one >log
grep -q '1 passed, 0 failed' log
! grep -q one_more log
"$bin" >log
grep -q '2 passed, 0 failed' log
)
(
cd "$project"
cat >tests/process_stdin.test.goose <<'GOOSE'
import testing;
import process;
fn true_cmd(t: Test&) { let _, _, _ = t.command(["/bin/true"], ProcessOptions {}); }
GOOSE
bin=$("$runner" build tests/process_stdin.test.goose)
bash -c 'exec 0<&-; "$1" --exact tests/process_stdin::true_cmd' _ "$bin" >log
grep -q '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1, assertions=1' log
rm tests/process_stdin.test.goose
)
(
cd "$project"
rm tests/bad.test.goose
unset GOOSE_TEST_BINARY_echo
cat >goose-test.conf <<'CONF'
binary.echo=/bin/echo
profile.ci.backend=both
profile.ci.jobs=2
profile.ci.strict=true
group.basic=exclusive
CONF
"$runner" --list >log
test "$(wc -l <log)" = 5
"$runner" --list --format json >manifest
grep -q 'tests/plain::one_more' manifest
"$runner" --quiet >log
grep -q 'aggregate: 9 passed' log
test "$(wc -l <log)" = 1
"$runner" 'tests/basic::numbers[2]' --profile ci >log
grep -q 'aggregate: 2 passed' log
"$runner" --debug tests/basic::cli >log
grep -q 'aggregate: 1 passed' log
)
(
cd "$project"
cat >tests/fault.test.goose <<'GOOSE'
import os;
import testing;
fn exit(t: Test&) { exit(0); }
fn assert(t: Test&) { assert(false); }
fn spin(t: Test&) { while clock_ns() > 0 {} }
fn ok(t: Test&) { t.check(true); }
GOOSE
mv tests/basic.test.goose basic.saved
mv tests/plain.test.goose plain.saved
rc=0
"$runner" --verbose --isolation process --jobs 2 --timeout 1 --json results --junit report >log || rc=$?
test "$rc" = 124
grep -q 'CRASH tests/fault > exit' log
grep -q 'FAIL tests/fault > assert: assert failed' log
grep -q 'TIMEOUT tests/fault > spin' log
grep -q 'PASS tests/fault > ok' log
grep -q 'aggregate: 1 passed, 3 failed' log
grep -q 'tests/fault > exit' results
grep -q 'tests/fault > spin' report
"$runner" --failed --list >log
test "$(wc -l <log)" = 3
rc=0
"$runner" --failed tests/fault::exit --isolation process --retries 1 >log 2>&1 || rc=$?
test "$rc" = 1
grep -q 'Retry tests/fault.test.goose' log
grep -q 'CRASH tests/fault > exit' log
mv basic.saved tests/basic.test.goose
mv plain.saved tests/plain.test.goose
"$runner" tests/plain::one --isolation process --jobs 2 --quiet >log
grep -q 'aggregate: 1 passed' log
)
(
cd "$project"
# Both backends must replay the original selection, even if debug clears it.
printf '\ntests/plain::one native\n' >.cache/goose/history/tests/plain.test.goose.failed
"$runner" --failed tests/plain::one --both >log
grep -q 'aggregate: 2 passed' log
printf 'import testing;\nfn is_empty(t: Test&) {}\n' >tests/empty.test.goose
if "$runner" tests/empty::is_empty >log; then exit 1; fi
grep -q 'no assertions' log
"$runner" --help | grep -q -- '--isolation'
)
