#!/usr/bin/env bash
# Lightweight regression and timing checks for list, source-line caching and wrap batching.
set -euo pipefail
repo=$PWD
runner=$repo/goose-test
mkdir -p .cache/goose
out=$(mktemp -d "$PWD/.cache/goose/perf-XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
now_ms() { date +%s%N; }
elapsed() { echo $(( ($2 - $1) / 1000000 )); }

# M18 list: ordinary suites are listed from the scanner index without compiling.
mkdir -p "$out/list/tests"
cat >"$out/list/tests/small.test.goose" <<'SUITE'
import testing;
fn one(t: Test&) { t.check(true); }
fn two(t: Test&) { t.equal(1, 1); }
SUITE
(
    cd "$out/list"
    cat >expected <<'EOF'
tests/small::one (tests/small.test.goose:2)
tests/small::two (tests/small.test.goose:3)
EOF
    times=()
    for _ in 1 2 3; do
        start=$(now_ms)
        "$runner" list tests/small.test.goose >actual
        times+=("$(elapsed "$start" "$(now_ms)")")
    done
    cmp expected actual
    "$runner" list tests/small.test.goose --filter tests/small::two >filtered
    printf 'tests/small::two (tests/small.test.goose:3)\n' >want
    cmp want filtered
    if "$runner" list tests/small.test.goose --filter tests/small::missing >/dev/null 2>&1; then exit 1; fi
    echo "perf_review: list_ms=${times[0]},${times[1]},${times[2]}"
)
# A suite with an unresolved extern still validates through the wrapped path.
mkdir -p "$out/link/tests"
cat >"$out/link/tests/link.test.goose" <<'SUITE'
import testing;
extern fn missing_perf_symbol() -> i32;
fn link(t: Test&) { t.check(missing_perf_symbol() == 0); }
SUITE
(
    cd "$out/link"
    rc=0
    "$runner" list tests/link.test.goose >log 2>&1 || rc=$?
    test "$rc" = 1
    grep -Fq 'missing_perf_symbol' log
)

# M18 failure_source: a large failing suite keeps snippets and is read once per test.
mkdir -p "$out/big/tests"
{
    echo 'import testing;'
    for _ in $(seq 1 10000); do
        printf '// padding padding padding padding padding padding padding padding padding padding padding padding padding padding padding padding padding padding\n'
    done
    echo 'fn many(t: Test&) {'
    echo '    t.each(300) { i => t.check(false, "boom"); };'
    echo '}'
} >"$out/big/tests/big.test.goose"
(
    cd "$out/big"
    start=$(now_ms)
    rc=0
    "$runner" run tests/big.test.goose --native --verbose >log 2>&1 || rc=$?
    ms=$(elapsed "$start" "$(now_ms)")
    test "$rc" = 1
    test "$(grep -Fc 't.check(false, "boom");' log)" = 300
    grep -Fq '300 failed' log
    echo "perf_review: failure_source_ms=$ms"
)

# M18 prepare_wrap: many sibling entries are linked without one fork per entry.
mkdir -p "$out/wrap/tests/collision"
cp "$repo/tests/collision/collision.goose" "$repo/tests/collision/fixture.txt" "$out/wrap/tests/collision/"
cat >"$out/wrap/tests/collision.test.goose" <<'SUITE'
import testing;
import std;
import collision from "./collision";
fn wrap(t: Test&) {
    t.equal(value(), "wrapped fixture");
    t.equal(trim(embed_file("collision/fixture.txt")), "wrapped fixture");
}
SUITE
for i in $(seq 1 300); do echo "// sibling $i" >"$out/wrap/tests/sib$i.goose"; done
(
    cd "$out/wrap"
    start=$(now_ms)
    "$runner" run tests/collision.test.goose --native --quiet >log 2>&1
    ms=$(elapsed "$start" "$(now_ms)")
    grep -Fq '1 passed, 0 failed, 0 skipped' log
    hash=$(printf %s tests/collision.test.goose/parallel | sha256sum)
    wrap="$PWD/.cache/goose/gt-${hash%% *}/wrap"
    test -L "$wrap/tests/sib300.goose"
    test -L "$wrap/tests/collision"
    echo "perf_review: wrap_ms=$ms"
)
echo 'perf_review: all checks passed'
