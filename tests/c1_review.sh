#!/usr/bin/env bash
# Regression checks for direct suite access to runner internals (C1 mitigation).
set -euo pipefail
root=$PWD
runner=$root/goose-test
mkdir -p .cache/goose
out=$(mktemp -d "$PWD/.cache/goose/c1_review-XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
cd "$out"
expect() {
    local label=$1 want=$2 rc=0
    shift 2
    "$@" >"$out/$label.log" 2>&1 || rc=$?
    if (( rc != want )); then
        cat "$out/$label.log" >&2
        echo "c1_review: $label: expected exit $want, got $rc" >&2
        exit 1
    fi
}
must_grep() {
    grep -Fq -- "$2" "$out/$1.log" || { cat "$out/$1.log" >&2; echo "c1_review: $1: missing [$2]" >&2; exit 1; }
}
mkdir -p tests
cat >tests/forge.test.goose <<'SUITE'
import testing;
fn forge(t: Test&) {
    t.assertions = 100;
    t.check(true);
}
SUITE
expect forge_fields 3 "$runner" run tests/forge.test.goose --native --quiet
must_grep forge_fields 'suite may not access runner internals: assertions'
expect forge_list 3 "$runner" list tests/forge.test.goose
must_grep forge_list 'suite may not access runner internals: assertions'
cat >tests/forge_record.test.goose <<'SUITE'
import testing;
fn forge(t: Test&) {
    gt_record(t);
}
SUITE
expect forge_record 3 "$runner" run tests/forge_record.test.goose --native --quiet
must_grep forge_record 'suite may not access runner internals: gt_record'
cat >tests/forge_row.test.goose <<'SUITE'
import testing;
fn forge(t: Test&) {
    t.rows.push(Row { label: "fake", outcome: Outcome.Pass });
}
SUITE
expect forge_row 3 "$runner" run tests/forge_row.test.goose --native --quiet
must_grep forge_row 'suite may not access runner internals: rows'
cat >tests/forge_type.test.goose <<'SUITE'
import testing;
fn forge(t: Test&) {
    let fake = Row { name: "fake" };
}
SUITE
expect forge_type 3 "$runner" run tests/forge_type.test.goose --native --quiet
must_grep forge_type 'suite may not access runner internals: Row'
cat >tests/seed_ok.test.goose <<'SUITE'
import testing;
fn seed(t: Test&) {
    t.check(t.seed >= 1);
}
SUITE
expect seed_ok 0 "$runner" run tests/seed_ok.test.goose --native --quiet
# Comments and strings that mention internals stay allowed.
cat >tests/words.test.goose <<'SUITE'
import testing;
fn words(t: Test&) {
    t.equal("assertions gt_record Row", "assertions gt_record Row", "words");
    // t.assertions = 1; gt_record(t);
}
SUITE
expect words 0 "$runner" run tests/words.test.goose --native --quiet
echo 'c1_review: all checks passed'
