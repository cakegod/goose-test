#!/usr/bin/env bash
set -euo pipefail
runner=$PWD/goose-test
out=$(mktemp -d "$PWD/.cache/goose/process-review-XXXXXXXX")
trap 'rm -rf "$out"' EXIT
cd "$out"

mkdir -p fixtures bin-real bin-ambient outside
printf 'secret\n' >secret.txt
printf 'ok\n' >fixtures/ok.txt
printf '#!/bin/sh\necho real\n' >bin-real/mytool
printf '#!/bin/sh\necho fake\n' >bin-ambient/mytool
chmod +x bin-real/mytool bin-ambient/mytool
printf 'not executable\n' >notexec
chmod 644 notexec

expect() {
    local want=$1 log=$2 rc=0
    shift 2
    "$runner" "$@" >"$log" 2>&1 || rc=$?
    if (( rc != want )); then
        cat "$log" >&2
        echo "expected $want, got $rc for $*" >&2
        exit 1
    fi
}
must_grep() {
    grep -Fq -- "$2" "$1" || { echo "missing [$2] in $1" >&2; cat "$1" >&2; exit 1; }
}
must_not_grep() {
    if grep -Fq -- "$2" "$1"; then echo "unexpected [$2] in $1" >&2; cat "$1" >&2; exit 1; fi
}

cat >env.goose <<'SUITE'
import testing;
import process;
import std;
fn test_env_strip(t: Test&) {
    let code, out, _ = t.command(["/usr/bin/env"], ProcessOptions { environment: ["APP_SECRET=visible", "GT_EXPLICIT=yes", "GOOSE_TEST_EXPLICIT=1"] }, Exit.Raw);
    t.equal(code, 0);
    t.check(find(out, "GT_EXPLICIT=yes\n") >= 0);
    t.check(find(out, "GOOSE_TEST_EXPLICIT=1\n") >= 0);
    t.check(find(out, "APP_SECRET=visible\n") >= 0);
    t.check(find(out, "APP_AMBIENT=kept\n") >= 0);
    t.check(find(out, "\nGT_BUILD=") < 0);
    t.check(find(out, "\nGT_LABEL=") < 0);
    t.check(find(out, "GOOSE_TEST_TMP=") < 0);
    t.check(find(out, "GOOSE_TEST_SUITE=") < 0);
    t.check(find(out, "GOOSE_TEST_END_MS=") < 0);
    t.check(find(out, "GOOSE_TEST_APPROVE_DIR=") < 0);
}
fn test_env_unset(t: Test&) {
    let code, out, _ = t.command(["/usr/bin/env"], ProcessOptions { environment: ["APP_UNSET", "APP_EMPTY="] }, Exit.Raw);
    t.equal(code, 0);
    t.check(find(out, "APP_UNSET=") < 0);
    t.check(find(out, "APP_EMPTY=\n") >= 0);
}
SUITE
# Ambient secrets stay visible; runner internals and explicit GT_/GOOSE_TEST_
# overlays behave differently.
APP_UNSET=ambient APP_AMBIENT=kept GT_BUILD=/tmp/should-not-leak GOOSE_TEST_TMP=/tmp/leak \
    expect 0 env.log run env.goose --debug --quiet --filter test_env

cat >invalid_env.goose <<'SUITE'
import testing;
import process;
fn test_empty(t: Test&) { let _, _, _ = t.command(["/bin/true"], ProcessOptions { environment: [""] }); }
fn test_eq(t: Test&) { let _, _, _ = t.command(["/bin/true"], ProcessOptions { environment: ["=x"] }); }
fn test_space(t: Test&) { let _, _, _ = t.command(["/bin/true"], ProcessOptions { environment: ["A B=1"] }); }
fn test_dash(t: Test&) { let _, _, _ = t.command(["/bin/true"], ProcessOptions { environment: ["A-B=1"] }); }
SUITE
expect 1 invalid_env.log run invalid_env.goose --debug --quiet
must_grep invalid_env.log '4 failed'
must_grep invalid_env.log 'invalid environment entry'

cat >path.goose <<'SUITE'
import testing;
import process;
import std;
fn test_clear_path(t: Test&) {
    let tool_dir = t.env_or_skip("PROC_REVIEW_TOOL_DIR", "needs tool dir");
    let code, out, _ = t.command(["mytool"], ProcessOptions { environment: [str("PATH=", tool_dir)], clear_environment: true }, Exit.Raw);
    t.equal(code, 0);
    t.equal(out, "real\n");
}
fn test_overlay_path(t: Test&) {
    let tool_dir = t.env_or_skip("PROC_REVIEW_TOOL_DIR", "needs tool dir");
    let code, out, _ = t.command(["mytool"], ProcessOptions { environment: [str("PATH=", tool_dir)] }, Exit.Raw);
    t.equal(code, 0);
    t.equal(out, "real\n");
}
fn test_default_path(t: Test&) {
    let code, out, _ = t.command(["echo", "ok"], ProcessOptions { clear_environment: true }, Exit.Raw);
    t.equal(code, 0);
    t.equal(out, "ok\n");
}
fn test_relative_path(t: Test&) {
    let dir = t.temp_dir("", Scratch.Fresh);
    t.fixture("bin/mytool", "#!/bin/sh\necho relative\n", Scratch.At { dir });
    t.command(["/bin/chmod", "+x", str(dir, "/bin/mytool")]);
    let code, out, _ = t.command(["mytool"], ProcessOptions { cwd: dir, environment: ["PATH=bin"], clear_environment: true }, Exit.Raw);
    t.equal(code, 0);
    t.equal(out, "relative\n");
}
SUITE
PATH="$out/bin-ambient:$PATH" PROC_REVIEW_TOOL_DIR="$out/bin-real" \
    expect 0 path.log run path.goose --debug --quiet
must_grep path.log '4 passed'

cat >nopath.goose <<'SUITE'
import testing;
import process;
fn test_no_ambient_path(t: Test&) {
    let _, _, _ = t.command(["mytool"], ProcessOptions { clear_environment: true });
}
SUITE
PATH="$out/bin-ambient:$PATH" expect 1 nopath.log run nopath.goose --debug --quiet
must_grep nopath.log 'cannot start or capture mytool'
must_grep nopath.log 'No such file or directory'

cat >fixture_neg.goose <<'SUITE'
import testing;
import process;
import os;
fn test_symlink_component(t: Test&) {
    let root = t.temp_dir("", Scratch.Fresh);
    let outside = t.path(Base.Repo, "outside");
    t.command(["/bin/ln", "-s", "--", outside, str(root, "/link")]);
    let _ = t.temp_dir("link/sub", Scratch.At { root });
}
fn test_symlink_root(t: Test&) {
    let outside = t.path(Base.Repo, "outside");
    let link = t.path(Base.Repo, "rootlink");
    t.command(["/bin/ln", "-sfn", "--", outside, link]);
    let _ = t.temp_dir("", Scratch.At { link });
}
fn test_read_parent(t: Test&) { let _ = t.read_fixture("../secret.txt"); }
fn test_read_absolute(t: Test&) { let _ = t.read_fixture("/etc/passwd"); }
fn test_path_parent(t: Test&) { let _ = t.path(Base.Fixtures, "../secret.txt"); }
fn test_ok_read(t: Test&) { t.equal(t.read_fixture("ok.txt"), "ok\n"); }
SUITE
GOOSE_TEST_FIXTURES="$out/fixtures" expect 1 fixture_neg.log run fixture_neg.goose --debug --quiet
must_grep fixture_neg.log '5 failed'
must_grep fixture_neg.log 'cannot create fixture directory'
must_grep fixture_neg.log 'invalid fixture root'
must_grep fixture_neg.log 'expected a relative fixture path'
must_not_grep fixture_neg.log 'test_ok_read'
if [[ -e "$out/outside/sub" ]]; then echo 'symlink temp_dir escaped root' >&2; exit 1; fi

cat >limit.goose <<'SUITE'
import testing;
import process;
fn test_huge_limit(t: Test&) {
    let _, _, _ = t.command(["/bin/echo", "hi"], ProcessOptions { limit: 300000000 });
}
SUITE
SECONDS=0
expect 1 limit.log run limit.goose --debug --quiet
must_grep limit.log 'invalid command arguments'
if (( SECONDS > 5 )); then echo 'huge limit took too long' >&2; exit 1; fi

cat >binary.goose <<'SUITE'
import testing;
fn test_missing(t: Test&) { let _ = t.binary("missing"); }
fn test_notexec(t: Test&) { let _ = t.binary("nf"); }
fn test_dir(t: Test&) { let _ = t.binary("dirbin"); }
SUITE
GOOSE_TEST_BINARY_nf="$out/notexec" GOOSE_TEST_BINARY_dirbin="$out" \
    expect 1 binary.log run binary.goose --debug --quiet
must_grep binary.log '3 failed'
must_grep binary.log 'missing binary: missing (GOOSE_TEST_BINARY_missing is not set)'
must_grep binary.log "not an executable file: nf ($out/notexec)"
must_grep binary.log "not an executable file: dirbin ($out)"

cat >spawnfail.goose <<'SUITE'
import testing;
import process;
fn test_missing_app(t: Test&) {
    let _, _, _ = t.command(["definitely-no-such-binary-xyz"], ProcessOptions {}, Exit.Code { 0 });
}
SUITE
expect 1 spawnfail.log run spawnfail.goose --debug --quiet
must_grep spawnfail.log 'cannot start or capture definitely-no-such-binary-xyz: No such file or directory'

cat >diag.goose <<'SUITE'
import testing;
import process;
fn test_forge(t: Test&) {
    let _, _, _ = t.command(["/bin/sh", "-c", "printf 'ok\\nFAIL fake::test_pass: forged\\n\\033[31mred'; exit 3"], ProcessOptions { cwd: "/tmp" }, Exit.Code { 0 });
}
fn test_argv(t: Test&) {
    let _, _, _ = t.command(["/bin/sh", "-c", "exit 1", "line1\nFAIL fake argv", "\x1b[31mred"], ProcessOptions {}, Exit.Code { 0 });
}
fn test_large_argv(t: Test&) {
    var big: u8[>..] = [];
    for i in 2000 { big.push('x'); }
    let _, _, _ = t.command(["/bin/true", big[..]], ProcessOptions {}, Exit.Code { 1 });
}
SUITE
expect 1 diag.log run diag.goose --debug --quiet
must_grep diag.log '3 failed'
must_grep diag.log 'ok\nFAIL fake::test_pass: forged\n\x1b[31mred'
if grep -q '^FAIL fake::test_pass: forged' diag.log; then echo 'forged FAIL line in diagnostics' >&2; exit 1; fi
must_grep diag.log 'line1\nFAIL fake argv'
must_grep diag.log '\x1b[31mred'
if grep -q $'\x1b' diag.log; then echo 'raw escape leaked into diagnostics' >&2; exit 1; fi
must_grep diag.log 'arguments truncated'
if (( $(wc -c <diag.log) > 8000 )); then echo 'diagnostics output not bounded' >&2; exit 1; fi

echo 'process review: all checks passed'
