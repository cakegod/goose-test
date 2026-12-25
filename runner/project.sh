# Sourced only for project mode. Configuration is data, never shell code.
invalid() { echo "goose-test: $*" >&2; exit 2; }
project_options() {
    local profile=default line key value name arg dir file item selector= format=text listing=0
    local -A settings=() override=() modules=()
    local -a paths=() candidates=() all=() index=()
    while (($#)); do
        arg=$1; shift
        case $arg in
            --list) listing=1;;
            --failed) retry_previous=1; opts+=(--failed);;
            --debug|--native|--both)
                [[ -z ${override[backend]:-} || ${override[backend]} == "${arg#--}" ]] || invalid 'choose one backend'
                override[backend]=${arg#--};;
            --strict|--permissive)
                local policy=true
                [[ $arg == --strict ]] || policy=false
                [[ -z ${override[strict]:-} || ${override[strict]} == "$policy" ]] || invalid 'conflicting strict policies'
                override[strict]=$policy;;
            --quiet|--verbose|--timings|--allow-skipped|--fail-fast|--keep-failed) opts+=("$arg");;
            --profile|--format|--jobs|--suite-jobs|--json|--junit|--timeout|--isolation|--retries|--seed|--case)
                [[ -n ${1:-} && $1 != --* ]] || invalid "missing value for $arg"
                case $arg in
                    --profile) profile=$1;;
                    --format) format=$1;;
                    --seed) seed_value=$1; opts+=(--seed "$1");;
                    --case) opts+=(--case "$1");;
                    *) override[${arg#--}]=$1;;
                esac
                shift;;
            -*) invalid "unknown option $arg";;
            *) [[ -z $selector ]] || invalid 'expected a single selector'; selector=$arg;;
        esac
    done
    [[ $profile =~ ^[a-zA-Z0-9_-]+$ ]] || invalid 'invalid profile'
    local known=0 need_debug=0 need_native=0
    if [[ -f goose-test.conf ]]; then
        while IFS= read -r line || [[ -n $line ]]; do
            [[ -z $line || $line == '#'* ]] && continue
            key=${line%%=*}; value=${line#*=}
            [[ $key =~ ^[a-zA-Z0-9_.-]+$ && $line == *=?* ]] || invalid "invalid setting: $line"
            if [[ $key == profile.* ]]; then
                [[ $key == profile."$profile".* ]] || continue
                known=1; key=${key#profile."$profile".}
            fi
            case $key in
                path) paths+=("$value");;
                fixtures) [[ $value == /* ]] || value=$PWD/$value; export GOOSE_TEST_FIXTURES="$value";;
                binary.*) name=${key#binary.}; [[ $name =~ ^[a-zA-Z0-9_]+$ ]] || invalid 'invalid binary name'
                    [[ $value == /* ]] || value=$PWD/$value
                    export "GOOSE_TEST_BINARY_$name=$value";;
                group.*) name=${key#group.}; [[ $name =~ ^[a-zA-Z0-9_]+$ && $value =~ ^[a-zA-Z0-9_-]+$ ]] || invalid 'invalid resource group'
                    groups[$name]=$value;;
                backend|jobs|suite-jobs|strict|json|junit|timeout|isolation|retries) settings[$key]=$value;;
                *) invalid "unknown setting: $key";;
            esac
        done <goose-test.conf
    fi
    [[ $profile == default || $known == 1 ]] || invalid "unknown profile $profile"
    for key in "${!override[@]}"; do settings[$key]=${override[$key]}; done
    case ${settings[backend]:-native} in
        both) backends=(debug native);;
        native|debug) backends=("${settings[backend]:-native}");;
        *) invalid 'expected native, debug or both';;
    esac
    case ${settings[strict]:-true} in true) ;; false) opts+=(--permissive);; *) invalid 'invalid strict policy';; esac
    suite_jobs=${settings[suite-jobs]:-1}; worker_jobs=${settings[jobs]:-1}
    [[ $worker_jobs != auto ]] || worker_jobs=$(nproc)
    [[ $suite_jobs =~ ^[1-9][0-9]{0,2}$ && $worker_jobs =~ ^[1-9][0-9]{0,3}$ ]] || invalid 'invalid jobs'
    agg_json=${settings[json]:-}; agg_junit=${settings[junit]:-}
    deadline=${settings[timeout]:-300}; [[ $deadline =~ ^[1-9][0-9]{0,5}$ ]] || invalid 'invalid timeout'
    opts+=(--timeout "$deadline")
    isolation=${settings[isolation]:-thread}; retries=${settings[retries]:-0}
    [[ $retries =~ ^[0-9]{1,2}$ ]] || invalid 'invalid retry count'
    case $isolation in
        serial) suite_jobs=1; worker_jobs=1;;
        suite) worker_jobs=1;;
        thread|process) ;;
        *) invalid 'invalid isolation';;
    esac
    opts+=(--jobs "$worker_jobs")
    (( ${#paths[@]} )) || paths=(tests)
    local pattern=${selector%%\[*}
    for dir in "${paths[@]}"; do
        [[ -d $dir && $dir =~ ^[a-zA-Z0-9_/-]+$ ]] || invalid "invalid tests directory: $dir"
        for file in "$dir"/*.goose; do
            [[ -f $file ]] || continue
            [[ $file =~ ^([a-zA-Z0-9_-]+/)*[a-zA-Z_][a-zA-Z0-9_]*\.goose$ ]] || invalid "invalid suite path: $file"
            # Exact IDs identify a module by filename. Avoid reading unrelated suites.
            if [[ $pattern == *::* && ${file##*/} != "${pattern%%::*}.goose" ]]; then continue; fi
            candidates+=("$file")
        done
    done
    if (( ${#candidates[@]} == 0 )); then
        [[ -z $selector ]] || invalid 'no matching tests'
        invalid 'no Goose suites found'
    fi
    scanner_path
    local -A owners=()
    local last_file= id owner
    local keys history
    keys=$("$scanner" --index "${candidates[@]}") || exit 3
    while read -r file item; do
        [[ -n $file ]] || continue
        name=${item%%::*}
        if [[ $pattern == *::* ]]; then [[ $item == "$pattern" ]] || continue
        else [[ $item == *"$pattern"* ]] || continue; fi
        if (( retry_previous )); then
            if [[ $last_file != "$file" ]]; then
                last_file=$file; owners=()
                history=.cache/goose/history/$file.failed
                if [[ -s $history ]]; then
                    while read -r id owner; do
                        [[ -n $id ]] || continue
                        id=${id%%\[*}
                        owners[$id]+=" $owner"
                    done <"$history"
                fi
            fi
            [[ ${owners[$item]+set} ]] || continue
            if [[ ${owners[$item]} == *debug* ]]; then need_debug=1; scheduled[$file.debug]=1; fi
            if [[ ${owners[$item]} == *native* ]]; then need_native=1; scheduled[$file.native]=1; fi
        fi
        [[ ${modules[$name]:-$file} == "$file" ]] || invalid "ambiguous module: $name"
        if [[ ! ${modules[$name]+yes} ]]; then files+=("$file"); modules[$name]=$file; fi
        index+=("$item"); all+=("$file")
    done <<<"$keys"
    (( ${#files[@]} )) || invalid 'no matching tests'
    if (( listing )); then
        case $format in
            text) printf '%s\n' "${index[@]}";;
            json) printf '{"version":1,"tests":['; local sep=
                  for key in "${!index[@]}"; do printf '%s{"name":"%s","suite":"%s"}' "$sep" "${index[$key]}" "${all[$key]}"; sep=,; done; echo ']}';;
            *) invalid 'expected text or json';;
        esac
        exit 0
    fi
    export GT_PROJECT_PROFILE="$profile"
    [[ $format == text ]] || invalid '--format requires --list'
    if (( retry_previous )) && [[ ! ${override[backend]+set} ]]; then
        (( need_debug || need_native )) || invalid "unrecognized failure history, run a full suite first"
        auto_replay=1; backends=()
        if (( need_debug )); then backends+=(debug); fi
        if (( need_native )); then backends+=(native); fi
    fi
    if [[ $isolation == process ]]; then process_tasks
    elif [[ -n $selector ]]; then opts+=(--filter "$selector"); fi
}

# Build once per suite. Each scheduled function gets its own scratch directory,
# deadline and completion marker through the normal single-suite launcher.
process_tasks() {
    if [[ -n $selector ]]; then scope=filtered; fi
    local file i suffix=
    [[ ${backends[*]} == native ]] || invalid 'process isolation requires native execution'
    if [[ $selector == *'['* ]]; then suffix="[${selector#*\[}"; fi
    suite_count=${#files[@]}
    for file in "${files[@]}"; do
        artifacts[$file]=$("$0" build "$file") || exit 3
    done
    for i in "${!index[@]}"; do targets+=("${index[$i]}$suffix"); done
    files=("${all[@]}")
    suite_jobs=$worker_jobs
}

# A process can exit (even with status zero) before writing a result. Emit a
# failure for the function, not an anonymous passing or empty suite.
process_failure() {
    local id=${targets[$index]%%\[*} reason=CRASH history=$cache/history/$f.failed
    if (( rc == 124 || rc == 137 )); then reason=TIMEOUT; fi
    printf '[native] %s %s (exit %s)\n' "$reason" "$id" "$rc"
    printf '{"name":"%s","backend":"native","status":"fail","iterations":0,"ns":0,"message":"%s"}\n' "$id" "$reason" >"$tmp/$index.native.jsonl"
    printf '{"type":"summary","backend":"native","suite":"%s","passed":0,"failed":1,"skipped":0,"pending":0,"approved":0,"functions":1,"iterations":0,"assertions":0,"seed":%s,"scope":"filtered","selected":1,"executed":1,"stale":0}\n' "$f" "$seed_value" >>"$tmp/$index.native.jsonl"
    if [[ -n $agg_junit ]]; then printf '<testsuite tests="1" failures="1" suite="%s" backend="native"><testcase name="%s" classname="native"><failure>%s</failure></testcase></testsuite>\n' "$f" "$id" "$reason" >"$tmp/$index.native.xml"; fi
    printf 'fail %s\n' "$id" >"$tmp/$index.failure"
    apply_history "$history" native "$tmp/$index.failure"
}
