#!/usr/bin/env bash
set -euo pipefail
runner=$PWD/goose-test
mkdir -p .cache/goose
work=$(mktemp -d .cache/goose/agent-XXXXXXXX)
trap 'rm -rf "$work"' EXIT
(
cd "$work"
mkdir tests
"$runner" --api >tests/agent.goose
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
printf 'import testing;\nfn test_empty() {}\n' >tests/old.goose
if "$runner" --list >log 2>&1; then exit 1; fi
grep -Fq 'expected fn test_empty(t: Test&)' log
rm tests/old.goose
printf 'import testing;\nfn test_empty(t: Test&) {}\n' >tests/empty.goose
bin=$("$runner" build tests/empty.goose)
if "$bin" --exact empty::test_empty >log; then exit 1; fi
grep -Fq 'no assertions' log
)
