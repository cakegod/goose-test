#!/usr/bin/env bash
# Regression checks for assertion, generated, xfail and diagnostic review fixes.
set -euo pipefail
runner=$PWD/goose-test
mkdir -p .cache/goose
out=$(mktemp -d "$PWD/.cache/goose/soundness-XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
cd "$out"
mkdir -p tests
expect() {
    local label=$1 want=$2 rc=0
    shift 2
    "$@" >"$out/$label.log" 2>&1 || rc=$?
    if (( rc != want )); then
        cat "$out/$label.log" >&2
        echo "soundness_review: $label: expected exit $want, got $rc" >&2
        exit 1
    fi
}
must_grep() {
    grep -Fq -- "$2" "$out/$1.log" || { cat "$out/$1.log" >&2; echo "soundness_review: $1: missing [$2]" >&2; exit 1; }
}
must_grep_count() {
    local n
    n=$(grep -Fc -- "$2" "$out/$1.log" || true)
    if (( n != $3 )); then cat "$out/$1.log" >&2; echo "soundness_review: $1: [$2] count $n, expected $3" >&2; exit 1; fi
}
must_not_grep() {
    if grep -Fq -- "$2" "$out/$1.log"; then cat "$out/$1.log" >&2; echo "soundness_review: $1: unexpected [$2]" >&2; exit 1; fi
}

# M1: skip, pending and xfail inside generated continue all iterations.
cat >tests/gen.goose <<'SUITE'
import testing;
fn test_skip(t: Test&) {
    t.generated(4) { i, _ => if i == 1 { t.omit(Omit.Skip, "skip one"); }; t.check(true); };
}
fn test_pending(t: Test&) {
    t.generated(4) { i, _ => if i == 1 { t.omit(Omit.Pending, "later"); }; t.check(true); };
}
fn test_xfail(t: Test&) {
    t.generated(4) { i, _ => if i == 1 { t.xfail("known") { t.equal(1, 2); }; }; t.check(true); };
}
SUITE
expect gen_skip 0 "$runner" run tests/gen.goose --native --permissive --allow-skipped --quiet --filter test_skip --json -
must_grep gen_skip '3 passed, 0 failed, 1 skipped; 4 iterations; functions=1, assertions=3'
must_grep gen_skip '"passed":3'
must_grep gen_skip '"skipped":1'
must_grep gen_skip '"pending":0'
must_grep gen_skip '"iterations":4'
expect gen_pending 0 "$runner" run tests/gen.goose --native --permissive --allow-skipped --quiet --filter test_pending --json -
must_grep gen_pending '3 passed, 0 failed, 0 skipped; 4 iterations; functions=1, assertions=3, pending=1'
must_grep gen_pending '"pending":1'
must_grep gen_pending '"iterations":4'
expect gen_xfail 0 "$runner" run tests/gen.goose --native --permissive --allow-skipped --quiet --filter test_xfail --json -
must_grep gen_xfail '3 passed, 0 failed, 0 skipped; 4 iterations; functions=1, assertions=4, pending=1'
must_grep gen_xfail '"pending":1'

# M3 and M-API-3: NaN/Inf handling and approximate modes.
cat >tests/floats.goose <<'SUITE'
import testing;
fn make_nan() -> f64 { let zero = 0.0; return zero / zero; }
fn make_inf() -> f64 { let zero = 0.0; return 1.0 / zero; }
fn test_nan_sorted(t: Test&) { t.named("bad") { t.is_sorted([2.0, make_nan(), 1.0]); }; }
fn test_nan_unique(t: Test&) { t.named("dup") { t.is_unique([make_nan(), make_nan()]); }; }
fn test_nan_approx(t: Test&) { t.named("approx") { t.approx_equal(make_nan(), make_nan(), 1.0); }; }
fn test_inf_approx(t: Test&) {
    t.approx_equal(make_inf(), make_inf(), 0.0);
    t.approx_equal(1.0, 999999.0, make_inf());
    t.approx_close(make_inf(), make_inf(), 0.0, Approx.Absolute);
}
fn test_modes(t: Test&) {
    t.approx_close(100.0, 101.0, 0.02, Approx.Relative);
    t.approx_close(1.0, 1.0, 0.0, Approx.Ulp);
}
fn test_ulp_far(t: Test&) { t.approx_close(1.0, 2.0, 1.0, Approx.Ulp); }
SUITE
expect floats 1 "$runner" run tests/floats.goose --native --verbose
must_grep floats 'NaN at index 1 is not sortable'
must_grep floats 'NaN at index 0 is not comparable'
must_grep floats 'NaN is not comparable; expected nan'
must_grep floats 'PASS floats::test_inf_approx'
must_grep floats 'PASS floats::test_modes'
must_grep floats 'expected 2.0 +/- 1.0 (ULP), got 1.0'
must_grep floats '2 passed, 4 failed'

# H4: setup errors are not xfail-able; matching expected checks become pending.
cat >tests/xf.goose <<'SUITE'
import testing;
fn test_missing(t: Test&) { t.xfail("known") { let _ = t.binary("missing_review_bin"); }; }
fn test_empty_each(t: Test&) { t.xfail("known") { t.each(0) { _ => t.check(true); }; }; }
fn test_bad_fixture(t: Test&) { t.xfail("known") { let _ = t.read_fixture("../secret.txt"); }; }
fn test_mismatch(t: Test&) { t.xfail("known", Site { src_file(), src_line() }, "equal") { t.check(false); }; }
fn test_match(t: Test&) { t.xfail("known", Site { src_file(), src_line() }, "equal") { t.equal(1, 2); }; }
SUITE
expect xf 1 "$runner" run tests/xf.goose --native --permissive --allow-skipped --verbose
must_grep xf 'xf.goose:2: failure: missing binary: missing_review_bin'
must_grep xf 'xf.goose:3: failure: empty parameter range'
must_grep xf 'xf.goose:4: failure: expected a relative fixture path'
must_grep xf 'xf.goose:5: failure: expected true, got false'
must_grep xf 'PENDING xf::test_match: pending: known (xf.goose:6: failure: expected 2, got 1)'
must_grep xf '0 passed, 4 failed, 0 skipped; 0 iterations; functions=5, assertions=2, pending=1'

# M10: reasons cannot forge log lines and truncation has one exact count.
long=$(head -c 5000 /dev/zero | tr '\0' 'a')
cat >tests/log.goose <<SUITE
import testing;
fn test_forge(t: Test&) { t.check(false, "line1\\nFAIL fake::test: forged"); }
fn test_long(t: Test&) { t.check(false, "$long"); }
SUITE
expect log 1 "$runner" run tests/log.goose --native --verbose
must_grep log 'line1\nFAIL fake::test: forged'
must_grep_count log 'bytes omitted' 1
if grep -q '^FAIL fake::test' "$out/log.log"; then
    cat "$out/log.log" >&2
    echo 'soundness_review: reason forged a FAIL line' >&2; exit 1
fi

echo 'soundness_review: all checks passed'
