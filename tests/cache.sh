#!/usr/bin/env bash
set -euo pipefail
# A source and its imported module stay unchanged; only the embedded bytes move.
root=$(mktemp -d .cache/goose/cache-XXXXXXXX)
trap 'rm -rf "$root"' EXIT
mkdir "$root/data"
cat >"$root/sample.test.goose" <<'SUITE'
import testing from "../../../testing";
import data from "./data";
fn bytes(t: Test&) { t.equal(payload(), "original"); }
SUITE
cat >"$root/data/data.goose" <<'MODULE'
fn payload() -> const u8[:] { return embed_file("bytes"); }
MODULE
printf original >"$root/data/bytes"
./goose-test run "$root/sample.test.goose"
if [[ -z ${GOOSE_CC:-} && ${GOOSE_TEST_CACHE:-1} == 1 && $(cc -v 2>&1) == *'gcc version '* ]]; then
    hash=$(printf '%s' "$root/sample.test.goose/parallel" | sha256sum)
    object=".cache/goose/gt-${hash%% *}/program.o"
    before=$(stat -c '%i %y' "$object")
    ./goose-test run "$root/sample.test.goose" >"$root/log"
    [[ $(stat -c '%i %y' "$object") == "$before" ]]
fi
printf modified >"$root/data/bytes"
if ./goose-test run "$root/sample.test.goose" --filter "$root/sample::bytes" >"$root/log"; then exit 1; fi
grep -q 'expected original, got modified' "$root/log"
