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
    diff -u <(tr ' ' '\n' <<<"$methods" | sort) <(public_methods "$source")
    diff -u <(public_methods "$source") <(./goose-test --api "$topic" | sed -nE 's/^t\.([[:alnum:]_]+)\(.*/\1/p' | sort)
done <runner/api.inc
test "$(./goose-test --api core | grep -c '^t\.')" = 5
test "$(./goose-test --api json_equal | grep -c '^t\.')" = 1
./goose-test --api json_equal | grep -Fxq 't.json_equal(actual: u8[:], expected: u8[:], reason: u8[:] = "")'
if ./goose-test --api unknown >/dev/null 2>&1; then exit 1; else test "$?" = 2; fi
diff -u <(cut -d' ' -f2- runner/api.inc | tr ' ' '\n' | sort -u) <(public_methods testing/*.goose process/process.goose)
# Every method should have a concrete call site in a checked suite.
missing=$(comm -23 <(public_methods testing/*.goose process/process.goose) <(
    grep -rhEo --include='*.goose' '\.[[:alnum:]_]+\(' tests examples |
        sed 's/^\.//;s/($//' | sort -u
))
if [[ -n $missing ]]; then echo "Missing API examples for $missing" >&2; exit 1; fi
# Every unary predicate takes the same trailing reason and location fields.
awk '
    /^fn / && /\(t, [[:alnum:]_]+(: [^,]+)?, reason: / {
        name=$2; sub(/[(<].*/, "", name)
        if (name !~ /^is_/ && name!="require_some") {print "Unexpected unary assertion: " name; exit 1}
        if (!/reason: u8\[:\] = "", file: u8\[:\] = src_file\(\), line: i64 = src_line\(\)/) exit 1
    }
' testing/*.goose
for pair in 'is_true is_false' 'is_empty is_not_empty' 'is_some is_none' 'is_present is_absent' \
            'less_than greater_than' 'contains excludes' 'contains_item excludes_item' \
            'hardlink symlink'; do
    grep -Fwq "$pair" runner/api.inc
done
