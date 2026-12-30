# Sourced only for project mode. Configuration is data, never shell code.
invalid() { echo "goose-test: $*" >&2; exit 2; }
invalid_conf() { local line=$1; shift; echo "goose-test: goose-test.conf:$line: $*" >&2; exit 2; }
conf_validate() {
    local line=$1 full=$2 suffix=$3 value=$4 name
    case $suffix in
        fixtures) [[ -n $value ]] || invalid_conf "$line" "empty fixture root: $full";;
        binary.*) name=${suffix#binary.}; [[ $name =~ ^[a-zA-Z0-9_]+$ ]] || invalid_conf "$line" "invalid binary name: $full"
            [[ -n $value ]] || invalid_conf "$line" "empty binary path: $full";;
        group.*) name=${suffix#group.}; [[ $name =~ ^[a-zA-Z0-9_]+$ ]] || invalid_conf "$line" "invalid resource group name: $full"
            [[ $value =~ ^[a-zA-Z0-9_-]+$ ]] || invalid_conf "$line" "invalid resource group: $full";;
        backend) case $value in native|debug|both) ;; *) invalid_conf "$line" "expected native, debug or both: $full";; esac;;
        jobs) [[ $value == auto || $value =~ ^[1-9][0-9]{0,3}$ ]] || invalid_conf "$line" "invalid jobs: $full";;
        suite-jobs) [[ $value =~ ^[1-9][0-9]{0,2}$ ]] || invalid_conf "$line" "invalid suite-jobs: $full";;
        strict) [[ $value == true || $value == false ]] || invalid_conf "$line" "invalid strict policy: $full";;
        json|junit) [[ -n $value ]] || invalid_conf "$line" "empty report path: $full";;
        timeout) [[ $value =~ ^[1-9][0-9]{0,5}$ ]] || invalid_conf "$line" "invalid timeout: $full";;
        isolation) case $value in thread|suite|serial|process) ;; *) invalid_conf "$line" "invalid isolation: $full";; esac;;
        retries) [[ $value =~ ^[0-9]{1,2}$ ]] || invalid_conf "$line" "invalid retry count: $full";;
        *) invalid_conf "$line" "unknown setting: $full";;
    esac
}
project_options() {
    local profile=default line key value name arg dir file item selector= format=text listing=0
    local -A settings=() override=() modules=() profiles_seen=()
    local -A base_settings=() profile_settings=() base_binaries=() profile_binaries=() base_groups=() profile_groups=()
    local -a candidates=() all=() index=() run_only=()
    local saw_test=0
    local base_fixture= profile_fixture= base_has_fixture=0 profile_has_fixture=0
    local saw_quiet=0 saw_verbose=0 seed_set=0 case_set=0 case_value=
    local need_debug=0 need_native=0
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
            --quiet) saw_quiet=1; opts+=("$arg"); run_only+=("$arg");;
            --verbose) saw_verbose=1; opts+=("$arg"); run_only+=("$arg");;
            --timings|--allow-skipped|--fail-fast|--keep-failed) opts+=("$arg"); run_only+=("$arg");;
            --profile|--format|--jobs|--suite-jobs|--json|--junit|--timeout|--isolation|--retries|--seed|--case)
                [[ -n ${1:-} && $1 != --* ]] || invalid "missing value for $arg"
                case $arg in
                    --profile) profile=$1;;
                    --format) format=$1;;
                    --seed)
                        seed_set=1
                        [[ $1 =~ ^[0-9]{1,18}$ ]] || invalid 'Invalid value for --seed'
                        seed_value=$1; opts+=(--seed "$1"); run_only+=("$arg");;
                    --case)
                        case_set=1
                        [[ $1 =~ ^[0-9]{1,18}$ ]] || invalid 'Invalid value for --case'
                        case_value=$1; opts+=(--case "$1"); run_only+=("$arg");;
                    *)
                        override[${arg#--}]=$1
                        case $arg in --json|--junit|--jobs|--suite-jobs|--timeout|--isolation|--retries) run_only+=("$arg");; esac;;
                esac
                shift;;
            -*) invalid "unknown option $arg";;
            *) [[ -z $selector ]] || invalid 'expected a single selector'; selector=$arg;;
        esac
    done
    [[ $profile =~ ^[a-zA-Z0-9_-]+$ ]] || invalid 'invalid profile'
    (( !saw_quiet || !saw_verbose )) || invalid 'conflicting runner options'
    if (( listing )) && (( ${#run_only[@]} )); then
        invalid "option ${run_only[0]} cannot be used with --list"
    fi
    local known=0 line_no=0 raw full_key suffix is_profile=0 pname rest selected_profile norm
    if [[ -f goose-test.conf ]]; then
        while IFS= read -r raw || [[ -n $raw ]]; do
            line_no=$((line_no + 1))
            if (( line_no == 1 )); then raw=${raw#$'\xef\xbb\xbf'}; fi
            raw=${raw%$'\r'}
            raw="${raw#"${raw%%[![:space:]]*}"}"
            raw="${raw%"${raw##*[![:space:]]}"}"
            [[ -z $raw || $raw == '#'* ]] && continue
            if [[ $raw =~ ^(.*[^[:space:]])?[[:space:]]+#.*$ ]]; then
                raw=${BASH_REMATCH[1]}
                raw="${raw%"${raw##*[![:space:]]}"}"
            fi
            [[ $raw == *=* ]] || invalid_conf "$line_no" "expected key=value: $raw"
            full_key=${raw%%=*}; value=${raw#*=}
            full_key="${full_key%"${full_key##*[![:space:]]}"}"
            full_key="${full_key#"${full_key%%[![:space:]]*}"}"
            value="${value#"${value%%[![:space:]]*}"}"
            value="${value%"${value##*[![:space:]]}"}"
            [[ $full_key =~ ^[a-zA-Z0-9_.-]+$ && -n $full_key ]] || invalid_conf "$line_no" "invalid setting: $raw"
            suffix=$full_key
            is_profile=0
            selected_profile=1
            if [[ $suffix == profile.* ]]; then
                rest=${suffix#profile.}
                [[ $rest == *.* ]] || invalid_conf "$line_no" "unknown setting: $full_key"
                pname=${rest%%.*}; suffix=${rest#*.}
                [[ $pname =~ ^[a-zA-Z0-9_-]+$ ]] || invalid_conf "$line_no" "invalid profile name: $full_key"
                profiles_seen[$pname]=1
                is_profile=1
                [[ $pname == "$profile" ]] || selected_profile=0
                if (( selected_profile )); then known=1; fi
            fi
            if [[ $suffix == path ]]; then
                invalid_conf "$line_no" "path= is no longer supported; test files are discovered as *.test.goose anywhere in the project"
            fi
            conf_validate "$line_no" "$full_key" "$suffix" "$value"
            if (( ! selected_profile )); then continue; fi
            if (( is_profile )); then
                case $suffix in
                    fixtures) profile_fixture=$value; profile_has_fixture=1;;
                    binary.*) name=${suffix#binary.}; profile_binaries[$name]=$value;;
                    group.*) name=${suffix#group.}; profile_groups[$name]=$value;;
                    *) profile_settings[$suffix]=$value;;
                esac
            else
                case $suffix in
                    fixtures) base_fixture=$value; base_has_fixture=1;;
                    binary.*) name=${suffix#binary.}; base_binaries[$name]=$value;;
                    group.*) name=${suffix#group.}; base_groups[$name]=$value;;
                    *) base_settings[$suffix]=$value;;
                esac
            fi
        done <goose-test.conf
    fi
    [[ $profile == default || $known == 1 ]] || invalid "unknown profile $profile"
    for key in "${!base_settings[@]}"; do settings[$key]=${base_settings[$key]}; done
    for key in "${!profile_settings[@]}"; do settings[$key]=${profile_settings[$key]}; done
    for key in "${!override[@]}"; do settings[$key]=${override[$key]}; done
    for name in "${!base_binaries[@]}"; do
        value=${base_binaries[$name]}; [[ $value == /* ]] || value=$PWD/$value
        export "GOOSE_TEST_BINARY_$name=$value"
    done
    for name in "${!base_groups[@]}"; do groups[$name]=${base_groups[$name]}; done
    if (( base_has_fixture )); then
        value=$base_fixture; [[ $value == /* ]] || value=$PWD/$value
        export GOOSE_TEST_FIXTURES="$value"
    fi
    for name in "${!profile_binaries[@]}"; do
        value=${profile_binaries[$name]}; [[ $value == /* ]] || value=$PWD/$value
        export "GOOSE_TEST_BINARY_$name=$value"
    done
    for name in "${!profile_groups[@]}"; do groups[$name]=${profile_groups[$name]}; done
    if (( profile_has_fixture )); then
        value=$profile_fixture; [[ $value == /* ]] || value=$PWD/$value
        export GOOSE_TEST_FIXTURES="$value"
    fi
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
    local pattern=${selector%%\[*}
    if [[ -n $selector && $pattern != *::* ]]; then
        invalid "use full path suite::test instead of a short selector: $selector"
    fi
    local pattern_ns=${pattern%%::*}
    local -A seen_files=()
    local raw_file stem ns skip_helpers=0
    if [[ $pattern == *::* ]]; then skip_helpers=1; fi
    while IFS= read -r -d '' raw_file; do
        file=${raw_file#./}
        if [[ -L $file && ! -e $file ]]; then echo "goose-test: broken suite symlink: $file" >&2; exit 3; fi
        [[ -e $file || -L $file ]] || continue
        [[ -f $file ]] || invalid "invalid suite path: $file"
        if [[ $file == *.test.goose ]]; then
            stem=${file##*/}; stem=${stem%.test.goose}
            if [[ $stem == *.* ]]; then invalid "invalid test file name: dot in stem of $file; use a Goose identifier"; fi
            [[ $file =~ ^([a-zA-Z0-9_.-]+/)*[a-zA-Z_][a-zA-Z0-9_]*\.test\.goose$ ]] || invalid "invalid suite path: $file"
            ns=${file%.test.goose}
            if [[ -n $pattern && $ns != "$pattern_ns" ]]; then continue; fi
            saw_test=1
        else
            [[ $file =~ ^([a-zA-Z0-9_.-]+/)*[a-zA-Z_][a-zA-Z0-9_]*\.goose$ ]] || invalid "invalid suite path: $file"
            if (( skip_helpers )); then continue; fi
        fi
        [[ -z ${seen_files[$file]:-} ]] || continue
        seen_files[$file]=1
        candidates+=("$file")
    done < <(find . \( -path ./.cache -o -path ./.git -o -name .venv -o -name node_modules -o -name __pycache__ \) -prune -o \( -type f -o -type l \) \( -name '*.test.goose' -o -name '*.goose' \) -print0 | LC_ALL=C sort -z)
    if (( !saw_test )); then
        [[ -z $selector ]] || invalid 'no matching tests'
        invalid 'no Goose test files found (*.test.goose)'
    fi
    scanner_path
    local -A owners=()
    local last_file= id owner
    local keys history
    keys=$("$scanner" --index "${candidates[@]}") || exit 3
    while read -r file item; do
        [[ -n $file ]] || continue
        if [[ -n $pattern && $item != "$pattern" ]]; then continue; fi
        name=${item%%::*}
        if (( retry_previous )); then
            if [[ $last_file != "$file" ]]; then
                last_file=$file; owners=()
                history=.cache/goose/history/$file.failed
                if [[ -s $history ]]; then
                    while IFS= read -r line; do
                        [[ -n $line ]] || continue
                        owner=${line##* }
                        id=${line% *}
                        [[ -n $id && $id != "$line" ]] || continue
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
    local id=${targets[$index]%%\[*} reason=CRASH history=$cache/history/$f.failed shown
    if (( rc == 124 || rc == 137 )); then reason=TIMEOUT; fi
    shown=$(shown_name "$id")
    printf '[native] %s %s (exit %s)\n' "$reason" "$shown" "$rc"
    printf '{"name":"%s","backend":"native","status":"fail","iterations":0,"ns":0,"message":"%s"}\n' "$shown" "$reason" >"$tmp/$index.native.jsonl"
    printf '{"type":"summary","backend":"native","suite":"%s","passed":0,"failed":1,"skipped":0,"pending":0,"approved":0,"functions":1,"iterations":0,"assertions":0,"seed":%s,"scope":"filtered","selected":1,"executed":1,"stale":0}\n' "$f" "$seed_value" >>"$tmp/$index.native.jsonl"
    if [[ -n $agg_junit ]]; then printf '<testsuite tests="1" failures="1" suite="%s" backend="native"><testcase name="%s" classname="native"><failure>%s</failure></testcase></testsuite>\n' "$f" "$shown" "$reason" >"$tmp/$index.native.xml"; fi
    printf 'fail %s\n' "$id" >"$tmp/$index.failure"
    apply_history "$history" native "$tmp/$index.failure"
}
