# Run the same native artifact twice. Updates to failure history and snapshot
# approval are deliberately excluded from this comparison.
usage_regress() {
    echo 'Usage: goose-test regress SUITE.goose --filter suite::test_name --binary NAME GOOD BAD --check METHOD:LINE'
    echo 'Requires jq. GOOD must pass. BAD must fail only at the given suite assertion.'
}
invalid_regress() { echo "$*" >&2; usage_regress >&2; exit 2; }
if [[ ${1:-} == --help || ${1:-} == -h ]]; then usage_regress; exit 0; fi
(( $# )) || invalid_regress 'Missing suite'
suite=${1#./}; shift
selector=; app=; check=
while (($#)); do
    case $1 in
        --filter) (( $#>=2 )) || invalid_regress 'Missing selector'; selector=$2; shift 2;;
        --binary) (( $#>=4 )) || invalid_regress 'Missing binary name or executables'; app=$2; good=$3; bad=$4; shift 4;;
        --check) (( $#>=2 )) || invalid_regress 'Missing assertion'; check=$2; shift 2;;
        *) invalid_regress "Unexpected argument: $1";;
    esac
done
[[ $selector =~ ^[a-zA-Z_][a-zA-Z_0-9]*::test_[a-zA-Z_0-9]+(\[[^]]+\])?$ ]] || invalid_regress 'Use an exact test ID'
[[ $app =~ ^[a-zA-Z0-9_]+$ ]] || invalid_regress 'Invalid binary name'
[[ $check =~ ^[a-z_]+:[1-9][0-9]*$ && $check != setup:* ]] || invalid_regress 'Use an assertion and its suite line'
for exe in "$good" "$bad"; do
    [[ -f $exe && -x $exe ]] || invalid_regress "Not executable: $exe"
done
command -v jq >/dev/null || invalid_regress 'Install jq to compare JSONL events'
artifact=$("$0" build "$suite") || exit $?
work=$(mktemp -d "$cache/regress.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
trial() {
    local name=$1 exe=$2
    env "GOOSE_TEST_BINARY_$app=$(realpath -- "$exe")" GT_NATIVE_ARTIFACT="$artifact" GT_NO_HISTORY=1 \
        "$0" run "$suite" --native --strict --filter "$selector" --json "$work/$name" >"$work/$name.log" 2>&1
}
rc=0
trial good "$good" || rc=$?
if (( rc )); then cat "$work/good.log" >&2; echo 'Known-good implementation did not pass' >&2; exit "$rc"; fi
trial bad "$bad" || rc=$?
if (( rc!=1 )) || ! jq -en --slurpfile good "$work/good" --slurpfile bad "$work/bad" \
    --arg method "${check%:*}" --argjson line "${check##*:}" --arg suite "$suite" '
    def events: map(select(.status));
    def names: events | map(.name);
    ($bad | events | map(select(.status=="fail"))) as $errors |
    ($good[-1].passed>0 and $good[-1].assertions>0 and $good[-1].failed==0)
    and ($bad[-1].failed==($errors|length) and ($errors|length)>0)
    and (($good|names)==($bad|names))
    and all($errors[]; .file==$suite and .check==$method and .line==$line)
    ' >/dev/null; then
    cat "$work/bad.log" >&2
    echo "Expected the same cases and only $check failures on the known-bad implementation" >&2
    if (( rc>1 )); then exit "$rc"; fi
    exit 1
fi
echo "Confirmed $selector at $check on one native build (good passed, bad failed)"
