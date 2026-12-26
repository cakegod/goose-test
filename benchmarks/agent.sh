#!/usr/bin/env bash
# Score the supplied test suite against four paired behaviors. No model calls.
set -euo pipefail
runner=$(cd "$(dirname "$0")/.." && pwd)/goose-test
command -v jq >/dev/null || { echo 'This benchmark requires jq' >&2; exit 2; }
mkdir -p .cache/goose
work=$(mktemp -d .cache/goose/score-XXXXXXXX)
trap 'rm -rf "$work"' EXIT
cp -- "${1:-$(dirname "$runner")/benchmarks/agent.test.goose}" "$work/checks.test.goose"
(
cd "$work"
cat >good <<'APP'
#!/bin/sh
bad=0; [ "${0##*/}" = bad ] && bad=1
case $1 in
    items) if [ "$bad" = 1 ]; then printf abb; else printf aba; fi;;
    --invalid) echo 'invalid option' >&2; exit $((1-bad));;
    json) printf '{"prefix":"%0512d","items":[{"id":%d}]}' 0 "$((19-bad))" | tr 0 a;;
    update) if [ "$bad" = 1 ]; then printf modified >"$2"; fi
        echo 'invalid request' >&2; exit 1;;
    *) exit 2;;
esac
APP
chmod +x good
cp good bad
start=$(date +%s%3N)
for app in good bad; do
    export GOOSE_TEST_BINARY_app="$PWD/$app"
    rc=0
    "$runner" run checks.test.goose --debug --json - >"$app.jsonl" 2>"$app.log" || rc=$?
    if [[ $app == good && $rc != 0 || $app == bad && $rc != 1 ]]; then
        cat "$app.log" >&2; echo "unexpected $app exit $rc" >&2; exit 1
    fi
done
elapsed=$(( $(date +%s%3N) - start ))
jq -es 'length==5 and .[-1].passed==4 and .[-1].failed==0' good.jsonl >/dev/null
jq -es 'length==5 and .[-1].failed==4 and .[-1].stale==0' bad.jsonl >/dev/null
for pair in items:items_equal invalid:command json:json_equal preserve:preserve; do
    key=${pair%:*}; name="checks::$key"; display="checks > $key"; method=${pair#*:}
    jq -e -s --arg display "$display" --arg method "$method" '
        any(.[]; .name==$display and .check==$method and .status=="fail" and .line>0)' bad.jsonl >/dev/null
    mapfile -t args < <(jq -r --arg display "$display" 'select(.name==$display) | .replay[1:][]' bad.jsonl)
    rc=0
    "$runner" "${args[@]}" --json - >replay 2>log || rc=$?
    [[ $rc == 1 ]]
    jq -es --arg display "$display" --arg method "$method" '
        length==2 and .[0].name==$display and .[0].check==$method and .[-1].failed==1' replay >/dev/null
done
printf 'good=4 detected=4 replayed=4 source_bytes=%s jsonl_bytes=%s pair_ms=%s\n' \
    "$(wc -c <checks.test.goose)" "$(cat good.jsonl bad.jsonl | wc -c)" "$elapsed"
)
