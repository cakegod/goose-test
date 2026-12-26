#!/usr/bin/env bash
# Regression checks for --api type discovery and new concrete assertions.
set -euo pipefail
root=$PWD
runner=$root/goose-test
mkdir -p .cache/goose
out=$(mktemp -d "$PWD/.cache/goose/api_review-XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
cd "$out"
expect() {
    local label=$1 want=$2 rc=0
    shift 2
    "$@" >"$out/$label.log" 2>&1 || rc=$?
    if (( rc != want )); then
        cat "$out/$label.log" >&2
        echo "api_review: $label: expected exit $want, got $rc" >&2
        exit 1
    fi
}
must_grep() {
    grep -Fq -- "$2" "$out/$1.log" || { cat "$out/$1.log" >&2; echo "api_review: $1: missing [$2]" >&2; exit 1; }
}
must_not_grep() {
    if grep -Fq -- "$2" "$out/$1.log"; then cat "$out/$1.log" >&2; echo "api_review: $1: unexpected [$2]" >&2; exit 1; fi
}

# M12: option types and generic contracts are discoverable from --api.
expect api_all 0 "$runner" --api all
must_grep api_all 'struct Site { file: const u8[:], line: i64 }'
must_grep api_all 'struct ProcessOptions { input: const u8[:] = "", cwd: const u8[:] = "", timeout_ms: i64 = 10000, limit: i64 = 65536, environment: const (const u8[:])[:] = [], clear_environment: bool = false'
must_grep api_all 'enum Approx { Absolute, Relative, Ulp }'
must_grep api_all 'check_shrink<Value, Shrink, Accept>'
must_grep api_all 'Shrink(value) returns (next: Value, more: bool)'
must_grep api_all 't.check_shrink(input: Value, budget: i64 = 256, shrink: Shrink)'
must_grep api_all 't.it(name: u8[:]) { ... };'
must_grep api_all 't.each(n: i64, generated: bool) { i, rng => ... };'
must_not_grep api_all 't.named'
must_not_grep api_all 't.generated'
must_not_grep api_all 't.context'
expect api_command 0 "$runner" --api command
must_grep api_command 'struct ProcessOptions {'
must_grep api_command 'clear_environment: bool = false'
must_grep api_command 'enum Exit { Code { value: i64 }, Reject { hint: const u8[:], code: i64 = 1 }, Raw }'
must_grep api_command 't.command(argv: const (const u8[:])[:], opts: ProcessOptions = ProcessOptions {}, exit: Exit = Exit.Code { 0 }, reason: u8[:] = "") -> i64, u8[>..], u8[>..]'
expect api_shrink 0 "$runner" --api check_shrink
must_grep api_shrink '// check_shrink<Value, Shrink, Accept>:'
must_grep api_shrink 't.check_shrink(input: Value, budget: i64 = 256, shrink: Shrink) { value => predicate };'
must_not_grep api_shrink ', shrink)'
must_not_grep api_shrink 'input: Value, budget: i64 = 256, shrink)'
expect api_json 0 "$runner" --api json_equal
must_grep api_json 't.json_equal(actual: u8[:], expected: u8[:], reason: u8[:] = "")'
must_not_grep api_json 't.check('
expect api_unknown 2 "$runner" --api unknown

# M-API-1: new assertions pass with concrete call sites and expose values/reasons.
mkdir -p tests
cp "$root/tests/api_surface.test.goose" tests/api_surface.test.goose
expect surface 0 "$runner" run tests/api_surface.test.goose --native --quiet
cat >tests/api_fail.test.goose <<'SUITE'
import testing;
fn failures(t: Test&) {
    t.it("contains") { t.contains([1, 2], 3, "needle reason"); };
    t.it("not_contains") { t.not_contains([1, 2], 2, "excludes reason"); };
    t.it("nonempty") { t.nonempty("", "nonempty reason"); };
    t.it("between") { t.between(11, 0, 10, "between reason"); };
    t.it("starts_with") { t.starts_with("item", "x", "prefix reason"); };
    t.it("ends_with") { t.ends_with("item", "x", "suffix reason"); };
}
SUITE
expect failures 1 "$runner" run tests/api_fail.test.goose --native --quiet
must_grep failures 'expected to contain 3 in [1, 2] [needle reason]'
must_grep failures 'expected not to contain 2 in [1, 2] [excludes reason]'
must_grep failures 'expected nonempty value [nonempty reason]'
must_grep failures 'expected 11 between 0..10 [between reason]'
must_grep failures 'expected item to start with x [prefix reason]'
must_grep failures 'expected item to end with x [suffix reason]'
must_grep failures '0 passed, 6 failed'

echo 'api_review: all checks passed'
