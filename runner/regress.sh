# Run the same native artifact with snapshot copies of two binaries in fresh
# working directories. Updates to failure history and snapshot approval are
# deliberately excluded from this comparison.
usage_regress() {
    echo 'Usage: goose-test regress SUITE.test.goose --filter path::test --binary NAME GOOD BAD --check METHOD:LINE [--timeout SECONDS] [--repeat N]'
    echo 'Requires jq. GOOD must pass every trial. BAD must fail only at the given suite assertion in every trial.'
}
invalid_regress() { echo "$*" >&2; usage_regress >&2; exit 2; }
if [[ ${1:-} == --help || ${1:-} == -h ]]; then usage_regress; exit 0; fi
(( $# )) || invalid_regress 'Missing suite'
suite=${1#./}; shift
selector=; app=; check=; timeout=300; repeat=2
seen_filter=0; seen_binary=0; seen_check=0; seen_timeout=0; seen_repeat=0
while (($#)); do
    case $1 in
        --filter)
            (( $#>=2 )) || invalid_regress 'Missing selector'
            (( !seen_filter )) || invalid_regress 'Duplicate --filter'
            seen_filter=1; selector=$2; shift 2;;
        --binary)
            (( $#>=4 )) || invalid_regress 'Missing binary name or executables'
            (( !seen_binary )) || invalid_regress 'Duplicate --binary'
            seen_binary=1; app=$2; good=$3; bad=$4; shift 4;;
        --check)
            (( $#>=2 )) || invalid_regress 'Missing assertion'
            (( !seen_check )) || invalid_regress 'Duplicate --check'
            seen_check=1; check=$2; shift 2;;
        --timeout)
            (( $#>=2 )) || invalid_regress 'Missing timeout'
            (( !seen_timeout )) || invalid_regress 'Duplicate --timeout'
            seen_timeout=1; timeout=$2; shift 2;;
        --repeat)
            (( $#>=2 )) || invalid_regress 'Missing repeat count'
            (( !seen_repeat )) || invalid_regress 'Duplicate --repeat'
            seen_repeat=1; repeat=$2; shift 2;;
        *) invalid_regress "Unexpected argument: $1";;
    esac
done
[[ $selector =~ ^([a-zA-Z0-9_.-]+/)*[a-zA-Z_][a-zA-Z_0-9]*::[a-zA-Z_][a-zA-Z_0-9]*(\[[^]]+\])?$ ]] || invalid_regress 'Use an exact test ID'
[[ $app =~ ^[a-zA-Z0-9_]+$ ]] || invalid_regress 'Invalid binary name'
[[ $check =~ ^[a-z_]+:[1-9][0-9]*$ && $check != setup:* ]] || invalid_regress 'Use an assertion and its suite line'
[[ $timeout =~ ^[1-9][0-9]{0,3}$ ]] && (( timeout <= 3600 )) || invalid_regress 'Use --timeout 1..3600'
[[ $repeat =~ ^[1-9][0-9]{0,2}$ ]] || invalid_regress 'Use --repeat 1..99'
for exe in "$good" "$bad"; do
    [[ -f $exe && -x $exe ]] || invalid_regress "Not executable: $exe"
done
command -v jq >/dev/null || invalid_regress 'Install jq to compare JSONL events'
command -v sha256sum >/dev/null || invalid_regress 'sha256sum is required'

root=$PWD
runner="$here/$(basename -- "$0")"
good_real=$(realpath -- "$good" 2>/dev/null) || invalid_regress "Not executable: $good"
bad_real=$(realpath -- "$bad" 2>/dev/null) || invalid_regress "Not executable: $bad"
[[ $good_real != "$bad_real" ]] || invalid_regress 'Good and bad binaries resolve to the same file'
good_hash=$(sha256sum -- "$good_real" | cut -d' ' -f1)
bad_hash=$(sha256sum -- "$bad_real" | cut -d' ' -f1)
[[ $good_hash != "$bad_hash" ]] || invalid_regress 'Good and bad binaries have identical contents'

artifact=$("$runner" build "$suite") || exit $?
[[ -e $artifact && -x $artifact ]] || { echo 'Build did not produce an executable artifact' >&2; exit 3; }

cache_dir="$root/$cache"
mkdir -p "$cache_dir" || exit 2
work=$(mktemp -d "$cache_dir/regress.XXXXXXXX") || exit 2
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/x" "$work/y" || exit 2
cp -- "$good_real" "$work/x/impl" || { echo "Cannot snapshot $good" >&2; exit 2; }
cp -- "$bad_real" "$work/y/impl" || { echo "Cannot snapshot $bad" >&2; exit 2; }
chmod 700 "$work/x/impl" "$work/y/impl" || exit 2
good_exe="$work/x/impl"
bad_exe="$work/y/impl"
[[ $(sha256sum -- "$good_exe" | cut -d' ' -f1) == "$good_hash" ]] || { echo 'Good snapshot changed while copying' >&2; exit 1; }
[[ $(sha256sum -- "$bad_exe" | cut -d' ' -f1) == "$bad_hash" ]] || { echo 'Bad snapshot changed while copying' >&2; exit 1; }
artifact_hash=$(sha256sum -- "$artifact" | cut -d' ' -f1)

project_hash() {
    {
        find "$root" \( -path "$root/.cache" -o -path "$root/.git" \) -prune -o -type f -print0 |
            sort -z | xargs -0 -r sha256sum
        find "$root" \( -path "$root/.cache" -o -path "$root/.git" \) -prune -o -type l -printf 'L %p -> %l\n' |
            sort
    } | sha256sum | cut -d' ' -f1
}
project_baseline=$(project_hash)

check_integrity() {
    local now
    [[ $(sha256sum -- "$good_exe" | cut -d' ' -f1) == "$good_hash" ]] || { echo 'Good snapshot binary changed during the trials' >&2; return 1; }
    [[ $(sha256sum -- "$bad_exe" | cut -d' ' -f1) == "$bad_hash" ]] || { echo 'Bad snapshot binary changed during the trials' >&2; return 1; }
    [[ $(sha256sum -- "$artifact" | cut -d' ' -f1) == "$artifact_hash" ]] || { echo 'Built test artifact changed during the trials' >&2; return 1; }
    now=$(project_hash)
    [[ $now == "$project_baseline" ]] || { echo 'Project or suite files changed during the trials' >&2; return 1; }
}

# Never inherit runner state or a caller's summary/label switches into trials.
declare -a scrub=()
mapfile -t env_entries < <(env)
for entry in "${env_entries[@]}"; do
    key=${entry%%=*}
    case $key in
        GT_*|GOOSE_TEST_*) scrub+=(-u "$key");;
    esac
done

make_cwd() {
    local cwd=$1 entry name
    local -a entries=()
    mkdir -p "$cwd" || return 1
    shopt -s nullglob dotglob
    entries=("$root"/*)
    shopt -u nullglob dotglob
    for entry in "${entries[@]}"; do
        name=${entry##*/}
        [[ $name == .cache || $name == .git ]] && continue
        ln -s -- "$entry" "$cwd/$name" || return 1
    done
}

trial() {
    local kind=$1 exe=$2 index=$3 json=$4 log=$5
    local cwd="$work/cwd-$index" rc=0
    check_integrity || return 1
    make_cwd "$cwd" || { echo "Cannot prepare trial directory $cwd" >&2; return 1; }
    (cd "$cwd" && env "${scrub[@]}" \
        "GOOSE_TEST_BINARY_$app=$exe" \
        GT_NATIVE_ARTIFACT="$artifact" \
        GT_NO_HISTORY=1 \
        "$runner" run "$suite" --native --strict --filter "$selector" \
        --json "$json" --timeout "$timeout") >"$log" 2>&1 || rc=$?
    trial_rc=$rc
    check_integrity || return 1
    return 0
}

good_json=; good_signature=; bad_signature=; case_count=0; failed_cases=0
trial_index=0
for ((round=0; round<repeat; round++)); do
    if (( round % 2 == 0 )); then kinds=(good bad); else kinds=(bad good); fi
    for kind in "${kinds[@]}"; do
        if [[ $kind == good ]]; then exe=$good_exe; else exe=$bad_exe; fi
        json="$work/$kind-$trial_index.jsonl"
        log="$work/$kind-$trial_index.log"
        trial "$kind" "$exe" "$trial_index" "$json" "$log" || exit 1
        rc=$trial_rc
        if [[ $kind == good ]]; then
            if (( rc != 0 )); then
                cat "$log" >&2
                echo 'Known-good implementation did not pass' >&2
                exit "$rc"
            fi
            if ! jq -s -e '
                def events: map(select(.status));
                (events | length) > 0
                and (.[-1].type == "summary")
                and (.[-1].failed == 0 and .[-1].passed > 0 and .[-1].assertions > 0)
                and (.[-1].skipped == 0 and .[-1].pending == 0)
                and all(events[]; .status == "pass")
            ' "$json" >/dev/null; then
                cat "$log" >&2
                echo 'Known-good implementation did not produce a valid passing summary' >&2
                exit 1
            fi
            signature=$(jq -s -c '
                ([.[] | select(.status) | {name, status}] | sort_by(.name)) +
                [.[-1] | {passed, failed, skipped, pending, assertions, iterations}]
            ' "$json") || exit 1
            if [[ -z $good_json ]]; then
                good_json=$json
                good_signature=$signature
                case_count=$(jq -s '
                    [.[] | select(.status)] as $events |
                    ([$events[] | (.iterations // 0)] | add // 0) as $iterations |
                    if $iterations > 0 then $iterations else ($events | length) end
                ' "$json") || exit 1
            elif [[ $signature != "$good_signature" ]]; then
                cat "$log" >&2
                echo 'Known-good implementation is not deterministic across trials' >&2
                exit 1
            fi
        else
            if (( rc != 1 )); then
                cat "$log" >&2
                echo "Expected the same cases and only $check failures on the known-bad implementation" >&2
                if (( rc > 1 )); then exit "$rc"; fi
                exit 1
            fi
            if ! jq -n -e --slurpfile good "$good_json" --slurpfile bad "$json" \
                --arg method "${check%:*}" --argjson line "${check##*:}" --arg suite "$suite" '
                def events: map(select(.status));
                def norm: sub("(\\[seed=[0-9]+,case=[0-9]+\\]| > seed=[0-9]+,case=[0-9]+)$"; "");
                ($good | events) as $ge |
                ($bad | events) as $be |
                ($be | map(select(.status == "fail"))) as $bf |
                ($good[-1]) as $gs |
                ($bad[-1]) as $bs |
                ($gs.type == "summary" and $gs.failed == 0 and $gs.passed > 0 and $gs.assertions > 0) and
                all($ge[]; .status == "pass") and
                ($bs.type == "summary") and
                (($ge | map(.name | norm) | sort) == ($be | map(.name | norm) | sort)) and
                (($bf | length) > 0) and
                ($bs.failed == ($bf | length)) and
                ($bs.passed == ($be | map(select(.status == "pass")) | length)) and
                all($be[]; .status == "pass" or .status == "fail") and
                all($bf[]; .status == "fail" and .file == $suite and .check == $method and .line == $line)
            ' >/dev/null; then
                cat "$log" >&2
                echo "Expected the same cases and only $check failures on the known-bad implementation" >&2
                exit 1
            fi
            signature=$(jq -s -c '
                ([.[] | select(.status) | {name, status, file, line, check}] | sort_by(.name)) +
                [.[-1] | {passed, failed, skipped, pending, assertions, iterations}]
            ' "$json") || exit 1
            if [[ -z $bad_signature ]]; then
                bad_signature=$signature
                failed_cases=$(jq -s '[.[] | select(.status == "fail")] | length' "$json") || exit 1
            elif [[ $signature != "$bad_signature" ]]; then
                cat "$log" >&2
                echo 'Known-bad implementation is not deterministic across trials' >&2
                exit 1
            fi
        fi
        trial_index=$((trial_index + 1))
    done
done
echo "Confirmed $selector at $check on one native build (good passed, bad failed; $trial_index trials, $failed_cases/$case_count cases failed; good sha256 $good_hash bad sha256 $bad_hash)"
