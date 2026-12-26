# Read the same registry as discovery. Get types and defaults from Goose.
NR == FNR {
    for (i = 2; i <= NF; i++) {
        topic[$i] = $1
        names[++count] = $i
    }
    next
}
function norm(text) {
    gsub(/[ \t]+/, " ", text)
    gsub(/^ /, "", text)
    gsub(/ $/, "", text)
    return text
}
/^(enum|struct) / {
    type = $2
    sub(/[<{].*/, "", type)
    block = $0
    if ($0 !~ /}/) {
        collecting = type
        next
    }
    if (!(type in types)) {
        types[type] = norm($0)
        type_name[++type_count] = type
    }
    next
}
collecting != "" {
    block = block " " $0
    if ($0 ~ /^}/) {
        types[collecting] = norm(block)
        sub(/, }/, " }", types[collecting])
        type_name[++type_count] = collecting
        collecting = ""
    }
    next
}
/^fn / {
    orig = $0
    name = $2
    sub(/[<(].*/, "", name)
    if (!(name in topic)) next
    sig = orig
    sub(/^fn [^(]+[(](owner|t)(, )?/, "(", sig)
    sub(/(, )?site: Site = Site \{ src_file\(\), src_line\(\) \}/, "", sig)
    # Ignore braces in defaults such as Exit.Code { 0 }.
    if (match(sig, /\)( -> [^{}]+)? \{/)) sig = substr(sig, 1, RSTART + RLENGTH - 3)
    if (name == "check_shrink") {
        sub(/\)/, ", shrink: Shrink)", sig)
    }
    if (orig ~ /<[^>]*Body/) {
        arg = ""
        if (name == "each") arg = (orig ~ /generated: bool/) ? "i, rng" : "value"
        if (name == "property_int_pair") arg = "a, b"
        if (name == "property_bytes") arg = "bytes"
        if (name == "in_sandbox") arg = "dir"
        sig = sig " { " (arg ? arg " => " : "") "... };"
    }
    if (orig ~ /<Predicate>/) sig = sig " { a, b => predicate };"
    if (orig ~ /<[^>]*Accept>/) sig = sig " { " (name == "check_int_pair" ? "a, b" : "value") " => predicate };"
    if (name == "check_shrink") notes[name] = "// check_shrink<Value, Shrink, Accept>: Value is the input type; Shrink(value) returns (next: Value, more: bool); Accept(value) returns bool"
    if (name == "require_some") notes[name] = "// require_some<T>: T is the optional value type"
    line = "t." name sig
    if (name in signature) signature[name] = signature[name] "\n" line
    else signature[name] = line
}
END {
    for (i = 1; i <= count; i++) {
        name = names[i]
        group = topic[name]
        if (query != "all" && query != group && query != name) continue
        if (!signature[name]) exit 1
        if (last != group) {
            print "// " group "  import testing;" (group == "process" ? " import process;" : "")
            if (!site_shown && ("Site" in types)) {
                print types["Site"]
                shown["Site"] = 1
                site_shown = 1
            }
            last = group
        }
        for (j = 1; j <= type_count; j++) {
            type = type_name[j]
            if (!shown[type] && signature[name] ~ (": " type "([ ,=)]|$)")) {
                print types[type]
                shown[type] = 1
            }
        }
        if (name in notes) print notes[name]
        nlines = split(signature[name], siglines, "\n")
        for (j = 1; j <= nlines; j++) print siglines[j]
    }
    if (!last) {
        print "Unknown API query. Run goose-test --api for topics." > "/dev/stderr"
        exit 2
    }
}
