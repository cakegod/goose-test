#!/usr/bin/env bash
# The scanner and --api consume the same method list. Check the actual
# declarations too, so an added alias cannot quietly escape the contract.
set -euo pipefail
export LC_ALL=C
public_methods() {
    sed -nE 's/^fn ([[:alnum:]_]+)(<[^>]+>)?\((t|owner|dir)[,)].*/\1/p' \
        "$@" | grep -v '^gt_' | sort
}
while read -r topic methods; do
    case $topic in
        core) source=testing/testing.goose;;
        process) source=process/process.goose;;
        *) source=testing/$topic.goose;;
    esac
    topic_methods() {
        if [[ $source == testing/generate.goose ]]; then public_methods "$source" | grep -vx each; else public_methods "$source"; fi
    }
    diff -u <(tr ' ' '\n' <<<"$methods" | sort -u) <(topic_methods | sort -u)
    diff -u <(topic_methods | sort -u) <(./goose-test --api "$topic" | sed -nE 's/^t\.([[:alnum:]_]+)\(.*/\1/p' | sort -u)
done <runner/api.inc
./goose-test --api command | grep -Fq 'exit: Exit = Exit.Code { 0 }, reason: u8[:] = "") -> i64, u8[>..], u8[>..]'
test "$(./goose-test --api core | grep -c '^t\.')" = 5
test "$(./goose-test --api json_equal | grep -c '^t\.')" = 1
./goose-test --api json_equal | grep -Fxq 't.json_equal(actual: u8[:], expected: u8[:], reason: u8[:] = "")'
if ./goose-test --api unknown >/dev/null 2>&1; then exit 1; else test "$?" = 2; fi
diff -u <(cut -d' ' -f2- runner/api.inc | tr ' ' '\n' | sort -u) <(public_methods testing/*.goose process/process.goose | sort -u)
# Every method should have a concrete call site in a checked suite.
missing=$(comm -23 <(public_methods testing/*.goose process/process.goose | sort -u) <(
    grep -rhEo --include='*.goose' '\.[[:alnum:]_]+\(' tests examples |
        sed 's/^\.//;s/($//' | sort -u
))
if [[ -n $missing ]]; then echo "Missing API examples for $missing" >&2; exit 1; fi
# Count every public declaration including overloads, across all topics.
test "$(public_methods testing/*.goose process/process.goose | wc -l)" -le 47
awk '
    /^fn / && /reason: u8\[:\] = ""/ && !/^fn gt_/ {
        if (!/reason: u8\[:\] = "", site: Site = Site \{ src_file\(\), src_line\(\) \}/) exit 1
    }
' testing/*.goose process/process.goose
