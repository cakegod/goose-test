# Read the same registry as discovery. Get types and defaults from Goose.
NR == FNR {
    for (i = 2; i <= NF; i++) {
        topic[$i] = $1
        names[++count] = $i
    }
    next
}
/^fn / {
    name = $2
    sub(/[<(].*/, "", name)
    if (!(name in topic)) next
    sig = $0
    sub(/^fn [^(]+[(](owner|t)(, )?/, "(", sig)
    sub(/(, )?file: u8\[:\] = src_file\(\), line: i64 = src_line\(\)/, "", sig)
    sub(/ \{( .*)?$/, "", sig)
    if (name == "check_shrink") sub(/\)/, ", shrink)", sig)
    if (/<[^>]*Body>/) {
        arg = ""
        if (name == "each") arg = "value"
        if (name == "generated" || name == "cases") arg = "i"
        if (name == "property") arg = "rng"
        if (name == "property_int_pair") arg = "a, b"
        if (name == "property_bytes") arg = "bytes"
        if (name == "in_sandbox") arg = "dir"
        sig = sig " { " (arg ? arg " => " : "") "... };"
    }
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
        print signature[name]
    }
    if (!last) {
        print "Unknown API query. Run goose-test --api for topics." > "/dev/stderr"
        exit 2
    }
}
