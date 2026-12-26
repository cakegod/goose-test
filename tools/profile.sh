#!/usr/bin/env bash
# Profile warm single-suite runs and list calls by shell phase and compiled
# runner phase. Usage: tools/profile.sh [run|rows|list|reports]...
set -euo pipefail
repo=$PWD
runner=$repo/goose-test
mkdir -p .cache/goose
out=$(mktemp -d "$PWD/.cache/goose/profile-XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
now_ms() { date +%s%N; }

# Populate compiler, scanner, wrap and build caches before measuring.
"$runner" run bench/split.test.goose --native --jobs 4 --quiet >/dev/null 2>&1 || true
"$runner" run bench/rows.test.goose --native --jobs 4 --quiet >/dev/null 2>&1 || true
"$runner" list bench/split.test.goose >/dev/null 2>&1 || true

median3() {
    local a=$1 b=$2 c=$3
    printf '%s\n' "$a" "$b" "$c" | sort -n | sed -n '2p'
}

profile_command() {
    local name=$1; shift
    local -a times=()
    local start end ms
    for _ in 1 2 3; do
        start=$(now_ms)
        "$runner" "$@" >/dev/null 2>&1 || true
        end=$(now_ms)
        times+=("$(( (end - start) / 1000000 ))")
    done
    ms=$(median3 "${times[@]}")
    local trace="$out/$name.trace" prof="$out/$name.prof" errlog="$out/$name.err"
    rm -f "$prof" "$trace" "$errlog"
    start=$(date +%s%N)
    PS4='+${EPOCHREALTIME} ${FUNCNAME[0]:-main}:${LINENO} ' \
        GOOSE_TEST_PROFILE_FILE="$prof" \
        bash -x "$runner" "$@" >/dev/null 2>"$trace" || true
    end=$(date +%s%N)
    # Separate runner profile records from xtrace when both share stderr.
    if [[ -f $prof ]]; then
        awk -F= '/^runner\./ {gsub(/ns$/,"",$2); printf "%s=%.2f\n", $1, $2/1000000}' "$prof" >"$out/$name.runner"
    else
        : >"$out/$name.runner"
    fi
    awk -v start_ns="$start" -v end_ns="$end" '
        function to_ms(t) { return t * 1000.0 }
        /^\+[0-9]+\.[0-9]+ [^ ]+:/ {
            t = $1; sub(/^\+/, "", t); tm = to_ms(t)
            where = $2; sub(/:$/, "", where); fn = where; sub(/:.*/, "", fn)
            cmd = $0; sub(/^\+[0-9]+\.[0-9]+ [^ ]+ /, "", cmd)
            if (have) {
                d = tm - prev
                if (d < 0) d = 0
                phase = classify(fn, prevcmd)
                acc[phase] += d
            } else {
                acc["shell_startup"] += tm - start_ns / 1000000.0
            }
            have = 1; prev = tm; prevcmd = cmd
        }
        function classify(fn, cmd) {
            if (fn ~ /^state/) return "input_hash_build_key"
            if (fn == "scanner_path") return "scanner_call"
            if (fn == "prepare_wrap") return "wrap_mirror"
            if (fn == "apply_history") return "history_durations"
            if (fn == "cleanup") return "cleanup"
            if (cmd ~ /flock|build\.lock|\.lock/) return "locks"
            if (cmd ~ /timeout -k 2/) {
                if (cmd ~ /goose run|tools\/goose run/) return "compile"
                return "binary_launch"
            }
            if (cmd ~ /goose build|tools\/goose build|compiler build|--offline.*-o /) return "compile"
            if (cmd ~ /apply_history|awk |sort -u|--\.failed|\.durations|\/times/) return "history_durations"
            if (cmd ~ /discover-|scanner.*--index|compiler-path/) return "scanner_call"
            if (cmd ~ /sha256sum|GT_BUILD=/) return "input_hash_build_key"
            if (cmd ~ /mktemp|rm -rf.*test\.|mkdir -p .*\.cache/) return "setup"
            return "argument_parse"
        }
        END {
            if (have && end_ns > 0) {
                d = to_ms(end_ns / 1000000000.0) - prev
                if (d > 0) acc[classify(fn, prevcmd)] += d
            }
            printf "wall_ms=%d\n", '"$ms"'
            order[1]="shell_startup"; order[2]="argument_parse"; order[3]="setup"; order[4]="scanner_call";
            order[5]="input_hash_build_key"; order[6]="wrap_mirror"; order[7]="locks"; order[8]="compile";
            order[9]="binary_launch"; order[10]="history_durations"; order[11]="cleanup"; order[12]="other";
            total = 0
            for (i=1; i<=11; i++) { total += acc[order[i]] }
            other = to_ms(end_ns / 1000000000.0) - (start_ns / 1000000.0) - total
            if (other < 0) other = 0
            printf "phase.shell_startup=%.2f\n", acc["shell_startup"]
            printf "phase.argument_parse=%.2f\n", acc["argument_parse"]
            printf "phase.setup=%.2f\n", acc["setup"]
            printf "phase.scanner_call=%.2f\n", acc["scanner_call"]
            printf "phase.input_hash_build_key=%.2f\n", acc["input_hash_build_key"]
            printf "phase.wrap_mirror=%.2f\n", acc["wrap_mirror"]
            printf "phase.locks=%.2f\n", acc["locks"]
            printf "phase.compile=%.2f\n", acc["compile"]
            printf "phase.binary_launch=%.2f\n", acc["binary_launch"]
            printf "phase.history_durations_shell=%.2f\n", acc["history_durations"]
            printf "phase.cleanup=%.2f\n", acc["cleanup"]
            printf "phase.other_trace_overhead=%.2f\n", other
        }
    ' "$trace" >"$out/$name.phases"
    echo "=== $name: $*"
    cat "$out/$name.phases"
    if [[ -s $out/$name.runner ]]; then
        sed 's/^runner\./runner./' "$out/$name.runner"
    fi
    # Stderr from the compiler or runner is not phase timing; keep unexpected lines visible.
    grep -vE '^(\+|\+\+|\+\+\+)[0-9]' "$trace" | grep -vE '^runner\.' | head -5 >"$out/$name.extra" || true
    if [[ -s $out/$name.extra ]]; then
        echo "--- non-trace output"
        cat "$out/$name.extra"
    fi
}

subjects=("$@")
if (( ${#subjects[@]} == 0 )); then subjects=(run rows list reports); fi
for subject in "${subjects[@]}"; do
    case $subject in
        run) profile_command run run bench/split.test.goose --native --jobs 4 --quiet ;;
        rows) profile_command rows run bench/rows.test.goose --native --jobs 4 --quiet ;;
        list) profile_command list list bench/split.test.goose ;;
        reports) profile_command reports run bench/rows.test.goose --native --jobs 4 --quiet --json "$out/report.jsonl" --junit "$out/report.xml" ;;
        *) echo "unknown profile subject: $subject" >&2; exit 2 ;;
    esac
done
