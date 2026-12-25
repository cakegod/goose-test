import .control;
fn binary(t, name: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> const u8[:] {
    var path: u8[>..] = [];
    if !env(str("GOOSE_TEST_BINARY_", name), path) || !file_exists(path) { t.gt_fail_raw(str("missing binary: ", name), file, line); }
    let start = t.binary_paths.len;
    t.binary_paths.append(path);
    return t.binary_paths[start..];
}
// Environment gates for opt-in project modes. env_or_skip returns the value or
// skips with a reason naming the missing variable; env_lines_or_skip parses a
// newline-separated list into a flat NUL-separated list (split(result, 0)).
fn env_or_skip(t, name: u8[:], hint: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    var value: u8[>..] = [];
    if !env(name, value) || value.len == 0 {
        t.skip(str(hint, ": set ", name), file, line);
    }
    return value;
}
fn env_lines_or_skip(t, name: u8[:], hint: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    let raw = t.env_or_skip(name, hint, file, line);
    var out: u8[>..] = [];
    for line in split(raw, '\n') {
        if line.len == 0 { continue; }
        if out.len > 0 { out.push(0); }
        out.append(line);
    }
    if out.len == 0 { t.skip(str(hint, ": ", name, " contains no paths"), file, line); }
    return out;
}
// Suite arguments after the runner's `--` separator. The runner exports only
// the count of trailing arguments (GOOSE_TEST_SUITE_ARGC), so raw_args never
// depends on the runner's fixed argument layout.
fn raw_args(t, file: u8[:] = src_file(), line: i64 = src_line()) -> u8[:][>..] {
    let all = args();
    var raw_count: u8[>..] = [];
    if !env("GOOSE_TEST_SUITE_ARGC", raw_count) {
        t.fail("GOOSE_TEST_SUITE_ARGC is not set; run suite arguments through goose-test", file, line);
        return [];
    }
    let count, ok = parse_int(raw_count);
    if !ok || count < 0 || count > all.len {
        t.fail(str("invalid GOOSE_TEST_SUITE_ARGC: ", show(raw_count)), file, line);
        return [];
    }
    var out: u8[:][>..] = [];
    for i in all.len - count..all.len { out.push(all[i]); }
    return out;
}
