#!/usr/bin/env bash
# Regression checks for the adversarial review findings in `goose-test regress`.
set -euo pipefail
runner=$PWD/goose-test
mkdir -p .cache/goose
out=$(mktemp -d "$PWD/.cache/goose/regress-review-XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
proj=$out/proj
mkdir -p "$proj/tests" "$proj/.cache/goose"
cd "$proj"

cat >good <<'EXE'
#!/bin/sh
case "$1" in
    a) printf A ;;
    b) printf B ;;
    *) printf '' ;;
esac
EXE
cat >bad <<'EXE'
#!/bin/sh
printf '%s' "$1"
EXE
chmod +x good bad

cat >tests/upper.goose <<'SUITE'
import testing;
import process;
fn test_upper(t: Test&) {
    let app = t.binary("app");
    t.each([["a", "A"], ["b", "B"], ["", ""]]) { row =>
        let _, out, _ = t.command([app, row[0]]);
        t.bytes_equal(out, row[1]);
    };
}
SUITE
line=$(grep -n 't.bytes_equal' tests/upper.goose | cut -d: -f1)
check="bytes_equal:$line"

run_regress() {
    local want=$1 label=$2; shift 2
    local rc=0 log="$out/$label.log"
    "$runner" regress "$@" >"$log" 2>&1 || rc=$?
    if (( rc != want )); then
        cat "$log" >&2
        echo "regress_review: $label: expected exit $want, got $rc" >&2
        exit 1
    fi
}
must_grep() {
    local label=$1 pattern=$2
    if ! grep -Fq -- "$pattern" "$out/$label.log"; then
        cat "$out/$label.log" >&2
        echo "regress_review: $label: missing [$pattern]" >&2
        exit 1
    fi
}
must_not_grep() {
    local label=$1 pattern=$2
    if grep -Fq -- "$pattern" "$out/$label.log"; then
        cat "$out/$label.log" >&2
        echo "regress_review: $label: unexpected [$pattern]" >&2
        exit 1
    fi
}
good_hash=$(sha256sum good | cut -d' ' -f1)
bad_hash=$(sha256sum bad | cut -d' ' -f1)

# H6: identical inputs cannot prove a regression.
run_regress 2 identical_path tests/upper.goose --filter upper::test_upper --binary app "$proj/good" "$proj/good" --check "$check"
must_grep identical_path 'resolve to the same file'
cp good identical_copy
run_regress 2 identical_copy tests/upper.goose --filter upper::test_upper --binary app "$proj/good" "$proj/identical_copy" --check "$check"
must_grep identical_copy 'identical contents'

# H7/M8: a normal proof passes, reports hashes and failed-case counts, and
# repeated ABBA trials are consistent.
run_regress 0 basic tests/upper.goose --filter upper::test_upper --binary app "$proj/good" "$proj/bad" --check "$check"
must_grep basic "Confirmed upper::test_upper at $check on one native build"
must_grep basic 'good sha256 '"$good_hash"
must_grep basic 'bad sha256 '"$bad_hash"
must_grep basic '4 trials, 2/3 cases failed'
run_regress 1 wrong_check tests/upper.goose --filter upper::test_upper --binary app "$proj/good" "$proj/bad" --check "bytes_equal:$((line + 1))"
must_grep wrong_check 'Expected the same cases'

# H7: a failing row in one trial and a passing row in the next is rejected.
cat >bad_alternate <<'EXE'
#!/bin/sh
state="__STATE__"
if [ ! -e "$state" ]; then
    : >"$state"
    printf '%s' "$1"
else
    case "$1" in
        a) printf A ;;
        b) printf B ;;
        *) printf '' ;;
    esac
fi
EXE
sed -i "s|__STATE__|$out/nondet-state|" bad_alternate
chmod +x bad_alternate
rm -f "$out/nondet-state"
run_regress 1 nondeterministic tests/upper.goose --filter upper::test_upper --binary app "$proj/good" "$proj/bad_alternate" --check "$check"
must_grep nondeterministic 'Expected the same cases'

# H6: a shared-cwd marker cannot make the bad binary fail only in its own trial.
cat >good_marker <<'EXE'
#!/bin/sh
: >.marker
case "$1" in
    a) printf A ;;
    b) printf B ;;
    *) printf '' ;;
esac
EXE
cat >bad_marker <<'EXE'
#!/bin/sh
if [ -f .marker ]; then
    printf '%s' "$1"
else
    case "$1" in
        a) printf A ;;
        b) printf B ;;
        *) printf '' ;;
    esac
fi
EXE
chmod +x good_marker bad_marker
run_regress 1 cwd_marker tests/upper.goose --filter upper::test_upper --binary app "$proj/good_marker" "$proj/bad_marker" --check "$check"
must_grep cwd_marker 'Expected the same cases'

# H6: self-modifying or project-mutating binaries are rejected.
cat >bad_selfmod <<'EXE'
#!/bin/sh
printf '\n# self-modification\n' >>"$0"
printf '%s' "$1"
EXE
chmod +x bad_selfmod
run_regress 1 selfmod tests/upper.goose --filter upper::test_upper --binary app "$proj/good" "$proj/bad_selfmod" --check "$check"
must_grep selfmod 'Bad snapshot binary changed during the trials'

cp tests/upper.goose "$out/upper.goose.backup"
cat >good_mutate <<EXE
#!/bin/sh
printf '\\n// mutated\\n' >>"$proj/tests/upper.goose"
case "\$1" in
    a) printf A ;;
    b) printf B ;;
    *) printf '' ;;
esac
EXE
chmod +x good_mutate
run_regress 1 suite_mutate tests/upper.goose --filter upper::test_upper --binary app "$proj/good_mutate" "$proj/bad" --check "$check"
must_grep suite_mutate 'Project or suite files changed during the trials'
cp "$out/upper.goose.backup" tests/upper.goose

cp bad "$out/bad.backup"
cat >good_rewrite <<EXE
#!/bin/sh
printf '#!/bin/sh\\nprintf "%%s" "\$1"\\n' >"$proj/bad"
case "\$1" in
    a) printf A ;;
    b) printf B ;;
    *) printf '' ;;
esac
EXE
chmod +x good_rewrite
run_regress 1 rewrite_bad tests/upper.goose --filter upper::test_upper --binary app "$proj/good_rewrite" "$proj/bad" --check "$check"
must_grep rewrite_bad 'Project or suite files changed during the trials'
cp "$out/bad.backup" bad

mkdir -p tests/helper
cat >tests/helper/helper.goose <<'SUITE'
fn helper_value() -> i64 { return 1; }
SUITE
cat >tests/mut.goose <<'SUITE'
import testing;
import process;
import helper from "./helper";
fn test_mut(t: Test&) {
    let app = t.binary("app");
    t.equal(helper_value(), 1);
    let _, out, _ = t.command([app, "a"]);
    t.bytes_equal(out, "A");
}
SUITE
mut_check="bytes_equal:$(grep -n 't.bytes_equal' tests/mut.goose | cut -d: -f1)"
cp tests/helper/helper.goose "$out/helper.goose.backup"
cat >good_import_mutate <<EXE
#!/bin/sh
printf '\\n// mutated\\n' >>"$proj/tests/helper/helper.goose"
case "\$1" in
    a) printf A ;;
    *) printf '' ;;
esac
EXE
chmod +x good_import_mutate
run_regress 1 import_mutate tests/mut.goose --filter mut::test_mut --binary app "$proj/good_import_mutate" "$proj/bad" --check "$mut_check"
must_grep import_mutate 'Project or suite files changed during the trials'
cp "$out/helper.goose.backup" tests/helper/helper.goose

# M8: generated properties normalize case names and can certify.
cat >tests/gen.goose <<'SUITE'
import testing;
import process;
fn test_gen(t: Test&) {
    let app = t.binary("app");
    t.generated(5) { i, r =>
        let _, out, _ = t.command([app, "abc"]);
        t.bytes_equal(out, "ABC");
    };
}
SUITE
gen_check="bytes_equal:$(grep -n 't.bytes_equal' tests/gen.goose | cut -d: -f1)"
cat >good_gen <<'EXE'
#!/bin/sh
printf ABC
EXE
cat >bad_gen <<'EXE'
#!/bin/sh
printf abc
EXE
chmod +x good_gen bad_gen
run_regress 0 generated tests/gen.goose --filter gen::test_gen --binary app "$proj/good_gen" "$proj/bad_gen" --check "$gen_check"
must_grep generated '1/5 cases failed'
must_grep generated 'Confirmed gen::test_gen'

# H8(regress)/M8: inherited runner state is scrubbed; --timeout is accepted;
# duplicate flags are rejected.
(
    export GT_SUMMARY_ONLY=1 GOOSE_TEST_LABEL_OVERRIDE=x GT_BUILD=/nonexistent
    run_regress 0 inherited_env tests/upper.goose --filter upper::test_upper --binary app "$proj/good" "$proj/bad" --check "$check"
)
must_not_grep inherited_env 'summary-only'
run_regress 0 timeout_ok tests/upper.goose --filter upper::test_upper --binary app "$proj/good" "$proj/bad" --check "$check" --timeout 10
run_regress 2 timeout_bad tests/upper.goose --filter upper::test_upper --binary app "$proj/good" "$proj/bad" --check "$check" --timeout 0
must_grep timeout_bad 'Use --timeout 1..3600'
run_regress 2 dup_check tests/upper.goose --filter upper::test_upper --binary app "$proj/good" "$proj/bad" --check "$check" --check "$check"
must_grep dup_check 'Duplicate --check'
run_regress 2 dup_binary tests/upper.goose --filter upper::test_upper --binary app "$proj/good" "$proj/bad" --binary app "$proj/good" "$proj/bad" --check "$check"
must_grep dup_binary 'Duplicate --binary'
run_regress 2 dup_filter tests/upper.goose --filter upper::test_upper --filter upper::test_upper --binary app "$proj/good" "$proj/bad" --check "$check"
must_grep dup_filter 'Duplicate --filter'

echo 'regress_review: all checks passed'
