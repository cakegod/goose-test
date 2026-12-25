# Read the same registry as discovery. Get types and defaults from Goose.
NR == FNR {
    for (i = 2; i <= NF; i++) {
        topic[$i] = $1
        names[++count] = $i
    }
    next
}
/^enum / { types[$2] = $0; type_name[++type_count] = $2 }
/^fn / {
    name = $2
    sub(/[<(].*/, "", name)
    if (!(name in topic)) next
    sig = $0
    sub(/^fn [^(]+[(](owner|t)(, )?/, "(", sig)
    sub(/(, )?site: Site = Site \{ src_file\(\), src_line\(\) \}/, "", sig)
    # Ignore braces in defaults such as Exit.Code { 0 }.
    if (match(sig, /\)( -> [^{}]+)? \{/)) sig = substr(sig, 1, RSTART + RLENGTH - 3)
    if (name == "check_shrink") sub(/\)/, ", shrink)", sig)
    if (/<[^>]*Body>/) {
        arg = ""
        if (name == "each") arg = "value"
        if (name == "generated") arg = "i, rng"
        if (name == "property_int_pair") arg = "a, b"
        if (name == "property_bytes") arg = "bytes"
        if (name == "in_sandbox") arg = "dir"
        sig = sig " { " (arg ? arg " => " : "") "... };"
    }
    if (/<Predicate>/) sig = sig " { a, b => predicate };"
    if (/<[^>]*Accept>/) sig = sig " { " (name == "check_int_pair" ? "a, b" : "value") " => predicate };"
    signature[name] = "t." name sig
}
END {
    for (i = 1; i <= count; i++) {
        name = names[i]
        group = topic[name]
        if (query != "all" && query != group && query != name) continue
        if (!signature[name]) exit 1
        if (last != group) {
            print "// " group "  import testing;" (group == "process" ? " import process;" : "")
            last = group
        }
        for (j = 1; j <= type_count; j++) {
            type = type_name[j]
            if (!shown[type] && signature[name] ~ (": " type "([ ,)]|$)")) {
                print types[type]
                shown[type] = 1
            }
        }
        print signature[name]
    }
    if (!last) {
        print "Unknown API query. Run goose-test --api for topics." > "/dev/stderr"
        exit 2
    }
}
