import .control;
extern fn gt_executable(path: const u8[:]) -> i32;
fn binary(t, name: u8[:], site: Site = Site { src_file(), src_line() }) -> const u8[:] {
    var path: u8[>..] = [];
    if !env(str("GOOSE_TEST_BINARY_", name), path) || path.len == 0 { t.gt_fail_raw(str("missing binary: ", name, " (GOOSE_TEST_BINARY_", name, " is not set)"), site.file, site.line); }
    if gt_executable(str(path, "\0")) != 0 { t.gt_fail_raw(str("not an executable file: ", name, " (", path, ")"), site.file, site.line); }
    let start = t.binary_paths.len;
    t.binary_paths.append(path);
    return t.binary_paths[start..];
}
enum EnvFormat { Raw, Lines }
fn env_or_skip(t, name: u8[:], hint: u8[:], format: EnvFormat = EnvFormat.Raw, site: Site = Site { src_file(), src_line() }) -> u8[>..] {
    var value: u8[>..] = [];
    if !env(name, value) || value.len == 0 {
        t.omit(Omit.Skip, str(hint, ": set ", name), site);
    }
    if format == EnvFormat.Lines { return gt_lines(t, value, name, hint, site.file, site.line); }
    return copy(value);
}
fn gt_lines(t, value: u8[:], name: u8[:], hint: u8[:], file: u8[:], line: i64) -> u8[>..] {
    var out: u8[>..] = [];
    for line in split(value, '\n') {
        if line.len == 0 { continue; }
        if out.len > 0 { out.push(0); }
        out.append(line);
    }
    if out.len == 0 { t.omit(Omit.Skip, str(hint, ": ", name, " contains no paths"), Site { file, line }); }
    return out;
}
// Suite arguments after the runner's `--` separator. The runner exports only
// the count of trailing arguments (GOOSE_TEST_SUITE_ARGC), so raw_args never
// depends on the runner's fixed argument layout.
fn raw_args(t, site: Site = Site { src_file(), src_line() }) -> u8[:][>..] {
    let all = args();
    var raw_count: u8[>..] = [];
    if !env("GOOSE_TEST_SUITE_ARGC", raw_count) {
        t.check(false, "GOOSE_TEST_SUITE_ARGC is not set; run suite arguments through goose-test", site);
        return [];
    }
    let count, ok = parse_int(raw_count);
    if !ok || count < 0 || count > all.len {
        t.check(false, str("invalid GOOSE_TEST_SUITE_ARGC: ", show(raw_count)), site);
        return [];
    }
    var out: u8[:][>..] = [];
    for i in all.len - count..all.len { out.push(all[i]); }
    return out;
}
