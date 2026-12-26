#!/usr/bin/env bash
# Edge-case and regression checks for warm-cache performance work.
set -euo pipefail
repo=$PWD
runner=$repo/goose-test
mkdir -p .cache/goose
out=$(mktemp -d "$PWD/.cache/goose/optimization-XXXXXXXX")
bg_pid=
cleanup() {
    if [[ -n ${bg_pid:-} ]]; then
        kill -KILL -- "-$bg_pid" 2>/dev/null || true
        kill -KILL "$bg_pid" 2>/dev/null || true
    fi
    rm -rf -- "$out"
}
trap cleanup EXIT
die() { printf 'optimization: %s\n' "$*" >&2; exit 1; }
expect() {
    local label=$1 want=$2 rc=0
    shift 2
    "$@" >"$out/$label.log" 2>&1 || rc=$?
    if (( rc != want )); then
        cat "$out/$label.log" >&2 || true
        die "$label: exit $rc, expected $want"
    fi
}
must_grep() {
    grep -Fq -- "$2" "$out/$1.log" || { cat "$out/$1.log" >&2 || true; die "$1: missing [$2]"; }
}
must_not_grep() {
    if grep -Fq -- "$2" "$out/$1.log"; then cat "$out/$1.log" >&2 || true; die "$1: unexpected [$2]"; fi
}
normalize_log() {
    sed -E -e "s|$out|OUT|g" -e 's/\.cache\/goose\/test\.[A-Za-z0-9]+/.cache\/goose\/test.TMP/g' \
        -e 's/: [0-9]+ ns$/: 0 ns/' -e 's/"ns":[0-9]+/"ns":0/g' "$1"
}

mkdir -p "$out/equal/tests"
: >"$out/equal/goose-test.conf"
cat >"$out/equal/tests/main.test.goose" <<'SUITE'
import testing;
fn mixed(t: Test&) {
    t.check(true);
    t.it("pass row") { t.check(true); };
    t.it("fail row") { t.equal(1, 2, "boom"); };
    t.it("skip row") { t.omit(Omit.Skip, "skip me"); };
    t.it("pending row") { t.omit(Omit.Pending, "later"); };
    t.it("row with space") { t.check(true); };
}
fn all_skip(t: Test&) { t.omit(Omit.Skip, "only skip"); }
fn plain(t: Test&) { t.check(true); }
SUITE
cat >"$out/equal/tests/helper.test.goose" <<'SUITE'
import testing;
fn helper(x: i64) -> i64 { return x; }
fn ok(t: Test&) { t.check(true); }
SUITE

# 1. Cold vs warm results must agree in text, normalized JSON, JUnit and history.
cold_rc=0
(cd "$out/equal" && "$runner" run tests/main.test.goose --native --permissive --allow-skipped --json "$out/cold.jsonl" --junit "$out/cold.xml") >"$out/cold.log" 2>&1 || cold_rc=$?
cp "$out/equal/.cache/goose/history/tests/main.test.goose.failed" "$out/cold.history"
warm_rc=0
(cd "$out/equal" && "$runner" run tests/main.test.goose --native --permissive --allow-skipped --json "$out/warm.jsonl" --junit "$out/warm.xml") >"$out/warm.log" 2>&1 || warm_rc=$?
(( cold_rc == 1 && warm_rc == 1 )) || die "cold/warm exit $cold_rc/$warm_rc, expected 1/1"
normalize_log "$out/cold.log" >"$out/cold.norm"
normalize_log "$out/warm.log" >"$out/warm.norm"
cmp -s "$out/cold.norm" "$out/warm.norm" || { diff -u "$out/cold.norm" "$out/warm.norm" >&2 || true; die 'cold and warm text differ'; }
sed -E 's/"ns":[0-9]+/"ns":0/g' "$out/cold.jsonl" >"$out/cold.norm.jsonl"
sed -E 's/"ns":[0-9]+/"ns":0/g' "$out/warm.jsonl" >"$out/warm.norm.jsonl"
cmp -s "$out/cold.norm.jsonl" "$out/warm.norm.jsonl" || die 'cold and warm JSON differ'
cmp -s "$out/cold.xml" "$out/warm.xml" || die 'cold and warm JUnit differ'
cmp -s "$out/cold.history" "$out/equal/.cache/goose/history/tests/main.test.goose.failed" || die 'cold and warm history differ' 

# 7. Failure/skip/pending text, JSON and JUnit agree for the same run.
must_grep cold 'FAIL tests/main > mixed > fail row:'
must_grep cold 'SKIP tests/main > mixed > skip row: skip me'
must_grep cold 'PENDING tests/main > mixed > pending row: later'
must_grep cold 'SKIP tests/main > all skip: only skip'
must_grep cold '3 passed, 1 failed, 2 skipped; 5 iterations;'
grep -Fq '"name":"tests/main > mixed > pass row","backend":"native","status":"pass"' "$out/cold.norm.jsonl" || die 'JSON missing pass row'
grep -Fq '"name":"tests/main > mixed > fail row","backend":"native","status":"fail"' "$out/cold.norm.jsonl" || die 'JSON missing fail row'
grep -Fq '"name":"tests/main > mixed > skip row","backend":"native","status":"skip"' "$out/cold.norm.jsonl" || die 'JSON missing skip row'
grep -Fq '"name":"tests/main > mixed > pending row","backend":"native","status":"pending"' "$out/cold.norm.jsonl" || die 'JSON missing pending row'
grep -Fq '"name":"tests/main > mixed > row with space","backend":"native","status":"pass"' "$out/cold.norm.jsonl" || die 'JSON missing spaced row'
grep -Fq '"type":"summary","backend":"native","suite":"tests/main.test.goose","passed":3,"failed":1,"skipped":2,"pending":1' "$out/cold.norm.jsonl" || die 'JSON summary counts mismatch'
grep -Fq '<testsuite tests="7" failures="1" skipped="3" pending="1"' "$out/cold.xml" || die 'JUnit testsuite counts mismatch'
grep -Fq '<testcase name="tests/main &gt; mixed &gt; fail row" classname="native"><failure>' "$out/cold.xml" || die 'JUnit missing fail row'
grep -Fq '<testcase name="tests/main &gt; mixed &gt; skip row" classname="native"><skipped type="skip" message="skip me"/>' "$out/cold.xml" || die 'JUnit missing skip row'
grep -Fq '<testcase name="tests/main &gt; mixed &gt; pending row" classname="native"><skipped type="pending" message="later"/>' "$out/cold.xml" || die 'JUnit missing pending row'

# 10. Exit codes 0, 1, 3 and 4.
expect exit0 0 bash -c 'cd "$1" && exec "$2" run tests/main.test.goose --native --quiet --filter tests/main::plain' _ "$out/equal" "$runner"
must_grep exit0 '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1'
expect exit3 3 bash -c 'cd "$1" && exec "$2" list tests/helper.test.goose' _ "$out/equal" "$runner"
must_grep exit3 'is not allowed in a .test.goose file'
expect exit4 4 bash -c 'cd "$1" && exec "$2" run tests/main.test.goose --native --quiet --permissive --filter tests/main::all_skip' _ "$out/equal" "$runner"
must_grep exit4 'UNRUN: no passing outcomes'

# 6. Filter forms: full path, row label with spaces, and empty filter semantics.
expect row_filter 0 bash -c 'cd "$1" && exec "$2" run tests/main.test.goose --native --quiet --filter "tests/main::mixed[row with space]"' _ "$out/equal" "$runner"
must_grep row_filter '1 passed, 0 failed, 0 skipped; 1 iterations'
# Current CLI rejects an empty option value before discovery; keep that strict behavior.
expect empty_filter 2 bash -c 'cd "$1" && exec "$2" run tests/main.test.goose --native --quiet --filter ""' _ "$out/equal" "$runner"
must_grep empty_filter 'Missing value for --filter'

# 2. Stale cache detection for changed, added and deleted inputs.
stale=$out/stale
mkdir -p "$stale/tests/lib"
: >"$stale/goose-test.conf"
cat >"$stale/tests/lib/lib.goose" <<'GOOSE'
fn version() -> const u8[:] { return "one"; }
GOOSE
cat >"$stale/tests/stale.test.goose" <<'SUITE'
import testing;
import lib from "./lib";
fn check_lib(t: Test&) { t.equal(version(), "one"); }
SUITE
expect stale_initial 0 bash -c 'cd "$1" && exec "$2" run tests/stale.test.goose --native --quiet' _ "$stale" "$runner"
must_grep stale_initial '1 passed, 0 failed, 0 skipped'
printf 'fn version() -> const u8[:] { return "two"; }\n' >"$stale/tests/lib/lib.goose"
expect stale_changed 1 bash -c 'cd "$1" && exec "$2" run tests/stale.test.goose --native --quiet' _ "$stale" "$runner"
must_grep stale_changed 'expected one, got two'
rm "$stale/tests/lib/lib.goose"
expect stale_deleted 3 bash -c 'cd "$1" && exec "$2" run tests/stale.test.goose --native --quiet' _ "$stale" "$runner"
printf 'fn version() -> const u8[:] { return "one"; }\n' >"$stale/tests/lib/lib.goose"
expect project_list_before 0 bash -c 'cd "$1" && exec "$2" --list' _ "$stale" "$runner"
printf 'fn test_bad() {}\n' >"$stale/tests/lib/extra.goose"
expect project_added_bad 3 bash -c 'cd "$1" && exec "$2" --list' _ "$stale" "$runner"
must_grep project_added_bad 'test functions belong in *.test.goose files'
rm "$stale/tests/lib/extra.goose"
printf 'import testing;\nfn added(t: Test&) { t.check(true); }\n' >"$stale/tests/added.test.goose"
expect project_added_suite 0 bash -c 'cd "$1" && exec "$2" --list' _ "$stale" "$runner"
must_grep project_added_suite 'tests/added::added'
rm "$stale/tests/added.test.goose"
expect project_deleted_suite 0 bash -c 'cd "$1" && exec "$2" --list' _ "$stale" "$runner"
must_not_grep project_deleted_suite 'tests/added::added'

# 3a. Independent suites run concurrently without sharing or corrupting history.
conc=$out/concurrent
mkdir -p "$conc/tests"
: >"$conc/goose-test.conf"
for name in a b; do
    cat >"$conc/tests/$name.test.goose" <<'SUITE'
import testing;
fn check(t: Test&) { t.check(false, "expected failure"); }
SUITE
done
( rc=0; cd "$conc" && "$runner" run tests/a.test.goose --native --quiet >"$out/conc-a.log" 2>&1 || rc=$?; echo "$rc" >"$out/conc-a.rc" ) &
pa=$!
( rc=0; cd "$conc" && "$runner" run tests/b.test.goose --native --quiet >"$out/conc-b.log" 2>&1 || rc=$?; echo "$rc" >"$out/conc-b.rc" ) &
pb=$!
wait "$pa" "$pb" || true
[[ $(<"$out/conc-a.rc") == 1 && $(<"$out/conc-b.rc") == 1 ]] || die 'concurrent suites returned wrong exit codes'
grep -Fq 'FAIL tests/a > check:' "$out/conc-a.log" || die 'concurrent suite a output wrong'
grep -Fq 'FAIL tests/b > check:' "$out/conc-b.log" || die 'concurrent suite b output wrong'
grep -Fqx 'tests/a::check native' "$conc/.cache/goose/history/tests/a.test.goose.failed" || die 'history a corrupted'
grep -Fqx 'tests/b::check native' "$conc/.cache/goose/history/tests/b.test.goose.failed" || die 'history b corrupted'
[[ $(wc -l <"$conc/.cache/goose/history/tests/a.test.goose.failed") == 1 ]] || die 'history a has extra entries'
[[ $(wc -l <"$conc/.cache/goose/history/tests/b.test.goose.failed") == 1 ]] || die 'history b has extra entries'

# 3b. Concurrent runs of the same suite serialize and leave one clean history entry.
same=$out/same
mkdir -p "$same/tests"
: >"$same/goose-test.conf"
cat >"$same/tests/same.test.goose" <<'SUITE'
import testing;
import process;
fn same(t: Test&) {
    let _, _, _ = t.command(["/bin/sh", "-c", "date +%s%N >> \"$MARKERS\"; sleep 0.25; date +%s%N >> \"$MARKERS\""], ProcessOptions {timeout_ms: 5000});
    t.check(false, "same failure");
}
SUITE
expect same_warm 1 bash -c 'cd "$1" && exec "$2" run tests/same.test.goose --native --quiet' _ "$same" "$runner"
rm -f "$same/.cache/goose/history/tests/same.test.goose.failed" "$out/markers"
export MARKERS="$out/markers"
( rc=0; cd "$same" && "$runner" run tests/same.test.goose --native --quiet >"$out/same-a.log" 2>&1 || rc=$?; echo "$rc" >"$out/same-a.rc" ) &
pa=$!
( rc=0; cd "$same" && "$runner" run tests/same.test.goose --native --quiet >"$out/same-b.log" 2>&1 || rc=$?; echo "$rc" >"$out/same-b.rc" ) &
pb=$!
wait "$pa" "$pb" || true
unset MARKERS
[[ $(<"$out/same-a.rc") == 1 && $(<"$out/same-b.rc") == 1 ]] || die 'same-suite concurrent exit codes wrong'
[[ $(wc -l <"$out/markers") == 4 ]] || die 'same-suite marker count wrong'
mapfile -t stamps <"$out/markers"
(( stamps[1] - stamps[0] >= 200000000 )) || die 'same-suite runs overlapped (first interval)'
(( stamps[3] - stamps[2] >= 200000000 )) || die 'same-suite runs overlapped (second interval)'
[[ $(wc -l <"$same/.cache/goose/history/tests/same.test.goose.failed") == 1 ]] || die 'same-suite history has extra lines'
grep -Fqx 'tests/same::same native' "$same/.cache/goose/history/tests/same.test.goose.failed" || die 'same-suite history corrupted'

# 4. Deep folders, a project root with spaces and a report path with spaces.
spaces=$out/project\ with\ space
mkdir -p "$spaces/tests/a/b/c" "$spaces/fixtures with space"
printf 'fixtures=fixtures with space\n' >"$spaces/goose-test.conf"
printf 'deep data\n' >"$spaces/fixtures with space/hello file.txt"
cat >"$spaces/tests/a/b/c/deep.test.goose" <<'SUITE'
import testing;
import process;
fn deep(t: Test&) {
    let _, out, _ = t.command(["/bin/cat", "fixtures with space/hello file.txt"]);
    t.equal(out, "deep data\n");
    t.it("row with space") { t.check(true); };
}
SUITE
expect deep_list 0 bash -c 'cd "$1" && exec "$2" list tests/a/b/c/deep.test.goose' _ "$spaces" "$runner"
must_grep deep_list 'tests/a/b/c/deep::deep (tests/a/b/c/deep.test.goose:3)'
expect deep_run 0 bash -c 'cd "$1" && exec "$2" run tests/a/b/c/deep.test.goose --native --quiet --filter "tests/a/b/c/deep::deep[row with space]" --json "$3/space report.jsonl" --junit "$3/space report.xml"' _ "$spaces" "$runner" "$out"
must_grep deep_run '1 passed, 0 failed, 0 skipped; 1 iterations'
grep -Fq '"name":"tests/a/b/c/deep > deep > row with space"' "$out/space report.jsonl" || die 'space report JSON missing row'
grep -Fq '<testcase name="tests/a/b/c/deep &gt; deep &gt; row with space"' "$out/space report.xml" || die 'space report JUnit missing row'
[[ -f "$spaces/.cache/goose/history/tests/a/b/c/deep.test.goose.failed" ]] || die 'deep history file missing'

# 5. A file named like a flag fails cleanly instead of being parsed as an option.
flag=$out/flag
mkdir -p "$flag/tests"
: >"$flag/goose-test.conf"
printf 'import testing;\nfn ok(t: Test&) { t.check(true); }\n' >"$flag/tests/--list.test.goose"
expect flag_direct 2 bash -c 'cd "$1" && exec "$2" run ./tests/--list.test.goose --native --quiet' _ "$flag" "$runner"
grep -Eq 'Invalid suite path|Unknown option' "$out/flag_direct.log" || die 'flag file gave wrong diagnostic'
must_not_grep flag_direct '1 passed'
expect flag_project 2 bash -c 'cd "$1" && exec "$2" --list' _ "$flag" "$runner"
grep -Eiq 'invalid suite path|unknown option' "$out/flag_project.log" || die 'flag project gave wrong diagnostic'
rm "$flag/tests/--list.test.goose"

# 8. A hard crash mid-run recovers surviving functions and reports CRASH.
crash=$out/crash
mkdir -p "$crash/tests"
: >"$crash/goose-test.conf"
cat >"$crash/tests/crash.test.goose" <<'SUITE'
import os;
import testing;
fn ok(t: Test&) { t.check(true); }
fn boom(t: Test&) { exit(0); }
SUITE
expect crash_run 1 bash -c 'cd "$1" && exec "$2" run tests/crash.test.goose --native --verbose' _ "$crash" "$runner"
must_grep crash_run 'PASS tests/crash > ok'
must_grep crash_run 'CRASH tests/crash > boom (exit 0; suite exited without completing)'
must_grep crash_run '1 passed, 1 failed, 0 skipped; 0 iterations; functions=2, assertions=1'

# 9. An interrupted run leaves no trusted partial state or stale history.
waitproj=$out/interrupt
mkdir -p "$waitproj/tests"
: >"$waitproj/goose-test.conf"
cat >"$waitproj/tests/wait.test.goose" <<'SUITE'
import testing;
import process;
fn ready(t: Test&) {
    let _, _, _ = t.command(["/bin/sh", "-c", "printf ready > \"$READY_FILE\"; sleep 10"], ProcessOptions {timeout_ms: 20000});
    t.check(true);
}
SUITE
readyfile=$out/ready.marker
rm -f "$readyfile"
( cd "$waitproj" && READY_FILE="$readyfile" exec setsid "$runner" run tests/wait.test.goose --native --quiet ) >"$out/wait.log" 2>&1 &
bg_pid=$!
saw_ready=0
for _ in $(seq 1 400); do
    if [[ -f $readyfile ]]; then saw_ready=1; break; fi
    kill -0 "$bg_pid" 2>/dev/null || break
    sleep 0.025
done
(( saw_ready )) || { cat "$out/wait.log" >&2 || true; die 'interrupt suite never became ready'; }
pgid=$(ps -o pgid= -p "$bg_pid" 2>/dev/null | tr -d ' ' || true)
[[ -n $pgid ]] || pgid=$bg_pid
kill -TERM -- "-$pgid" 2>/dev/null || true
sleep 0.1
kill -KILL -- "-$pgid" 2>/dev/null || true
wait "$bg_pid" 2>/dev/null || true
bg_pid=
cat >"$waitproj/tests/wait.test.goose" <<'SUITE'
import testing;
fn ready(t: Test&) { t.check(true); }
SUITE
expect interrupt_rerun 0 timeout 20 bash -c 'cd "$1" && exec "$2" run tests/wait.test.goose --native --quiet' _ "$waitproj" "$runner"
must_grep interrupt_rerun '1 passed, 0 failed, 0 skipped; 0 iterations; functions=1'
hist="$waitproj/.cache/goose/history/tests/wait.test.goose.failed"
if [[ -f $hist ]]; then
    if grep -Fq 'tests/wait' "$hist"; then die 'interrupted run left a failure history entry'; fi
fi
expect interrupt_failed 2 timeout 20 bash -c 'cd "$1" && exec "$2" run tests/wait.test.goose --native --failed --quiet' _ "$waitproj" "$runner"
must_grep interrupt_failed 'No recorded failures for tests/wait.test.goose'

# 11. Cached build keys are self-healing; stale, malformed or orphaned entries
# still rebuild into the real content-addressed build directory.
keyproj=$out/key
mkdir -p "$keyproj/tests"
: >"$keyproj/goose-test.conf"
cat >"$keyproj/tests/key.test.goose" <<'SUITE'
import testing;
fn ok(t: Test&) { t.equal(1, 1); }
SUITE
expect key_cold 0 bash -c 'cd "$1" && exec "$2" run tests/key.test.goose --native --quiet' _ "$keyproj" "$runner"
must_grep key_cold '1 passed, 0 failed, 0 skipped'
keyhash=$(printf '%s' 'tests/key.test.goose/parallel' | sha256sum)
keyhash=${keyhash%% *}
keyfile="$keyproj/.cache/goose/keys/tests/key.test.goose.parallel"
[[ -f $keyfile && $(<"$keyfile") == "$keyhash" ]] || die 'build key cache missing or wrong after cold run'
printf 'corrupt\n' >"$keyfile"
expect key_corrupt 0 bash -c 'cd "$1" && exec "$2" run tests/key.test.goose --native --quiet' _ "$keyproj" "$runner"
must_grep key_corrupt '1 passed, 0 failed, 0 skipped'
[[ $(<"$keyfile") == "$keyhash" ]] || die 'malformed build key was not repaired'
printf '%064d\n' 0 >"$keyfile"
expect key_orphan 0 bash -c 'cd "$1" && exec "$2" run tests/key.test.goose --native --quiet' _ "$keyproj" "$runner"
must_grep key_orphan '1 passed, 0 failed, 0 skipped'
[[ $(<"$keyfile") == "$keyhash" ]] || die 'orphaned build key was not repaired'
rm -rf "$keyproj/.cache/goose/gt-$keyhash"
expect key_rebuild 0 bash -c 'cd "$1" && exec "$2" run tests/key.test.goose --native --quiet' _ "$keyproj" "$runner"
must_grep key_rebuild '1 passed, 0 failed, 0 skipped'
[[ -x "$keyproj/.cache/goose/gt-$keyhash/tests" ]] || die 'missing build directory was not rebuilt'

# 12. Listing after a failed run ignores failure-history replay and matches a
# fresh listing exactly, for both text and row manifests.
histlist=$out/histlist
mkdir -p "$histlist/tests"
: >"$histlist/goose-test.conf"
cat >"$histlist/tests/hist.test.goose" <<'SUITE'
import testing;
fn bad(t: Test&) {
    t.check(false, "history failure");
    t.it("row one") { t.check(true); };
    t.it("row two") { t.check(true); };
}
SUITE
expect hist_list_fresh 0 bash -c 'cd "$1" && exec "$2" list tests/hist.test.goose' _ "$histlist" "$runner"
expect hist_rows_fresh 0 bash -c 'cd "$1" && exec "$2" list tests/hist.test.goose --rows' _ "$histlist" "$runner"
expect hist_fail 1 bash -c 'cd "$1" && exec "$2" run tests/hist.test.goose --native --quiet' _ "$histlist" "$runner"
expect hist_list 0 bash -c 'cd "$1" && exec "$2" list tests/hist.test.goose' _ "$histlist" "$runner"
cmp -s "$out/hist_list_fresh.log" "$out/hist_list.log" || die 'list differs after failure history'
cp "$out/hist_list.log" "$out/hist_list.first"
expect hist_list_again 0 bash -c 'cd "$1" && exec "$2" list tests/hist.test.goose' _ "$histlist" "$runner"
cmp -s "$out/hist_list.first" "$out/hist_list_again.log" || die 'warm list differs after failure history'
expect hist_rows 0 bash -c 'cd "$1" && exec "$2" list tests/hist.test.goose --rows' _ "$histlist" "$runner"
cmp -s "$out/hist_rows_fresh.log" "$out/hist_rows.log" || die 'row list differs after failure history'

# 13. Deleting state.wrap (and the wrap tree) repairs links silently without
# recompiling, and a missing state.wrap for an empty wrap does not leak an error.
wrapst=$out/wrapstate
mkdir -p "$wrapst/tests/lib"
: >"$wrapst/goose-test.conf"
printf 'fn value() -> const u8[:] { return "wrapped"; }\n' >"$wrapst/tests/lib/lib.goose"
cat >"$wrapst/tests/wrapstate.test.goose" <<'SUITE'
import testing;
import lib from "./lib";
fn wrapped(t: Test&) { t.equal(value(), "wrapped"); }
SUITE
expect wrapstate_cold 0 bash -c 'cd "$1" && exec "$2" run tests/wrapstate.test.goose --native --quiet' _ "$wrapst" "$runner"
must_grep wrapstate_cold '1 passed, 0 failed, 0 skipped'
wraphash=$(printf '%s' 'tests/wrapstate.test.goose/parallel' | sha256sum)
wraphash=${wraphash%% *}
wrapbuild="$wrapst/.cache/goose/gt-$wraphash"
rm -f "$wrapbuild/state.wrap"
rm -rf "$wrapbuild/wrap"
expect wrapstate_repair 0 bash -c 'cd "$1" && exec "$2" run tests/wrapstate.test.goose --native --quiet' _ "$wrapst" "$runner"
must_grep wrapstate_repair '1 passed, 0 failed, 0 skipped'
must_not_grep wrapstate_repair 'No such file or directory'
[[ -f "$wrapbuild/state.wrap" && -L "$wrapbuild/wrap/tests/lib" ]] || die 'wrap state was not repaired'
rm -f "$wrapbuild/state.wrap"
expect wrapstate_meta_repair 0 bash -c 'cd "$1" && exec "$2" run tests/wrapstate.test.goose --native --quiet' _ "$wrapst" "$runner"
must_grep wrapstate_meta_repair '1 passed, 0 failed, 0 skipped'
must_not_grep wrapstate_meta_repair 'No such file or directory'

echo 'optimization: all checks passed'
