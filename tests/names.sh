#!/usr/bin/env bash
# The scanner and --api consume the same method list. Check the actual
# declarations too, so an added alias cannot quietly escape the contract.
set -euo pipefail
export LC_ALL=C
public_methods() {
    sed -nE 's/^fn ([[:alnum:]_]+)(<[^>]+>)?\((t|owner|dir)[,)].*/\1/p' \
        testing/testing.goose process/process.goose | grep -v '^gt_' | sort
}
diff -u <(tr ' ' '\n' <runner/api.inc | sort) <(public_methods)
# Every method should have a concrete call site in a checked suite.
missing=$(comm -23 <(public_methods) <(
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
' testing/testing.goose
for pair in 'is_true is_false' 'is_empty is_not_empty' 'is_some is_none' 'is_present is_absent' \
            'less_than greater_than' 'contains excludes' 'contains_item excludes_item' \
            'each each_named' 'cases cases_named' 'hardlink symlink'; do
    grep -Fwq "$pair" runner/api.inc
done
