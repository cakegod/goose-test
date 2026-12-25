#!/usr/bin/env bash
set -euo pipefail
runner=$PWD/goose-test
out=$(mktemp -d .cache/goose/review-XXXXXXXX)
trap 'rm -rf "$out"' EXIT
cd "$out"
expect() {
    local want=$1 rc=0
    shift
    "$runner" "$@" >log 2>&1 || rc=$?
    if (( rc != want )); then cat log; echo "expected $want, got $rc for $*" >&2; exit 1; fi
}
cat >boundary.goose <<'SUITE'
import testing;
fn test_boundary(t: Test&) { t.approx_equal(1.0, 1.5, 0.5); }
fn test_prefix(t: Test&) {
    t.named("bytes-short") { t.bytes_equal("a", "ab"); };
    t.named("bytes-long") { t.bytes_equal("ab", "a"); };
    t.named("file-short") { t.file_bytes_equal(t.fixture("f", "a"), "ab"); };
    t.named("file-long") { t.file_bytes_equal(t.fixture("f", "ab"), "a"); };
    t.named("snapshot-short") { t.snapshot("a", t.fixture("f", "ab")); };
    t.named("snapshot-long") { t.snapshot("ab", t.fixture("f", "a")); };
}
SUITE
expect 1 verify boundary.goose
test "$(grep -c '1 passed, 6 failed' log)" = 2
test "$(grep -c 'first difference at byte 1' log)" = 12
