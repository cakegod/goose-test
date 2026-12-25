#!/usr/bin/env bash
set -euo pipefail
runner=$PWD/goose-test
mkdir -p .cache/goose
work=$(mktemp -d .cache/goose/agent-XXXXXXXX)
trap 'rm -rf "$work"' EXIT
(
cd "$work"
mkdir tests
"$runner" --api >tests/core.goose
# Neither comments nor string literals should pull in unrelated assertions.
echo '// t.snapshot()' >>tests/core.goose
echo 'fn test_literal(t: Test&) { t.equal("json_equal", "json_equal"); }' >>tests/core.goose
"$runner" core --both --json - >events 2>log
for mode in serial parallel; do
    key=$(printf 'tests/core.goose/%s' "$mode" | sha256sum)
    main=".cache/goose/gt-${key%% *}/main.goose"
    test -f "$main"
    if grep -q '^import testing\.' "$main"; then exit 1; fi
done
test "$(grep -c '"passed":4,"failed":0' events)" = 2
"$runner" --api example >tests/agent.goose
cat >upper <<'EXE'
#!/bin/sh
exec tr 'a-z' 'A-Z' <"$1"
EXE
chmod +x upper
printf 'binary.app=upper\n' >goose-test.conf
"$runner" agent --both --json - >events 2>log
test "$(grep -c '"passed":6,"failed":0' events)" = 2
test "$(grep -c '"assertions":12' events)" = 2
printf 'binary.app=/bin/cat\n' >goose-test.conf
rc=0
"$runner" agent --both --json - >events 2>log || rc=$?
test "$rc" = 1
test "$(grep -c '"passed":4,"failed":2' events)" = 2
test "$(grep -c '"check":"bytes_equal"' events)" = 4
grep -Fq '"replay":["goose-test","agent::test_upper[0]","--profile","default","--debug","--seed","1"]' events
printf 'import testing;\nfn test_is_empty() {}\n' >tests/old.goose
if "$runner" --list >log 2>&1; then exit 1; fi
grep -Fq 'expected fn test_is_empty(t: Test&)' log
# Selecting one module should not scan a different, invalid suite.
"$runner" agent::test_values --debug >log
grep -q 'scope=filtered' log
rm tests/old.goose
# Automatic replay must not cross-product two backends and two unrelated failures.
printf 'agent::test_values[1] debug\nagent::test_upper[0] native\n' >.cache/goose/history/tests/agent.goose.failed
printf 'binary.app=upper\n' >goose-test.conf
"$runner" --failed --json - >events 2>log
test "$(grep -c '"status":"pass"' events)" = 2
grep -Fq '"name":"agent::test_values[1]","backend":"debug"' events
grep -Fq '"name":"agent::test_upper[0]","backend":"native"' events
test ! -s .cache/goose/history/tests/agent.goose.failed
if command -v jq >/dev/null; then
    line=$(grep -n 't.bytes_equal(' tests/agent.goose | cut -d: -f1)
    probe=("$runner" regress tests/agent.goose --filter agent::test_upper --check "bytes_equal:$line" --binary app ./upper)
    cp .cache/goose/history/tests/agent.goose.failed before
    "${probe[@]}" /bin/cat
    # A pass, an unrelated failed exit check or a missing implementation cannot prove coverage.
    for candidate in ./upper /bin/false ./missing; do
        if "${probe[@]}" "$candidate" >log 2>&1; then exit 1; fi
    done
    cmp before .cache/goose/history/tests/agent.goose.failed
else echo 'SKIP regression proof tests require jq' >&2
fi
printf 'import testing;\nfn test_is_empty(t: Test&) {}\n' >tests/empty.goose
bin=$("$runner" build tests/empty.goose)
if "$bin" --exact empty::test_is_empty >log; then exit 1; fi
grep -Fq 'no assertions' log
)
