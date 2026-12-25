enum Scratch { Shared, Fresh, At { path: const u8[:] } }
fn temp_dir(t, relative: u8[:] = "", scope: Scratch = Scratch.Shared, site: Site = Site { src_file(), src_line() }) -> u8[>..] {
    match scope {
        At dir => {
            if dir.path.len == 0 || find(dir.path, "\0") >= 0 { t.gt_fail_raw("invalid fixture root", site.file, site.line); }
            if relative.len == 0 { return str(dir.path); }
            return t.gt_make_dir(dir.path, relative, site.file, site.line);
        },
        _ => {},
    }
    var base: u8[>..] = [];
    if !env("GOOSE_TEST_TMP", base) || base.len == 0 { t.gt_fail_raw("missing scratch directory: GOOSE_TEST_TMP is not set", site.file, site.line); }
    var name = str(base, "/case-", t.id);
    if t.iteration >= 0 { format(name, "-row-", t.iteration, "-seed-", t.seed); }
    if !make_dir(name) { t.gt_fail_raw(str("cannot create test directory: ", name), site.file, site.line); }
    match scope { Fresh => {
        format(name, "/", t.sandbox_id);
        t.sandbox_id++;
        if is_dir(name) || !make_dir(name) { t.gt_fail_raw(str("cannot create fresh sandbox: ", name), site.file, site.line); }
    }, _ => {}, }
    if relative.len > 0 { return t.gt_make_dir(name, relative, site.file, site.line); }
    return copy(name);
}
fn gt_check_fixture_path(t, relative: u8[:], label: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) {
    if find(relative, "\0") >= 0 { t.gt_fail_raw("NUL in fixture path", file, line); }
    for component in split(relative, '/') {
        if component.len == 0 || component == "." || component == ".." { t.gt_fail_raw(str("expected a relative fixture path: ", relative, " (", label, ")"), file, line); }
    }
}
struct Sandbox { test: Test&, root: const u8[:] }
fn gt_root(t: Test&) -> const u8[:] { return ""; }
fn gt_root(dir: Sandbox&) -> const u8[:] { return dir.root; }
fn gt_test(t: Test&) -> Test& { return t; }
fn gt_test(dir: Sandbox&) -> Test& { return dir.test; }
fn fixture(owner, relative: u8[:], data: u8[:], scope: Scratch = Scratch.Shared, site: Site = Site { src_file(), src_line() }) -> u8[>..] {
    let t .= gt_test(owner);
    let scoped = gt_root(owner);
    t.gt_check_fixture_path(relative, "fixture", site.file, site.line);
    if scoped.len > 0 {
        match scope { Shared => {}, _ => { t.gt_fail_raw("sandbox already sets root", site.file, site.line); }, }
        return t.gt_write(scoped, relative, data, site.file, site.line);
    }
    match scope {
        At dir => { return t.gt_write(dir.path, relative, data, site.file, site.line); },
        _ => { return t.gt_write(t.temp_dir("", scope, site), relative, data, site.file, site.line); },
    }
}
fn gt_write(t, base: u8[:], relative: u8[:], data: u8[:], file: u8[:], line: i64) -> u8[>..] {
    if base.len == 0 || find(base, "\0") >= 0 || gt_fixture(str(base, "\0"), str(relative, "\0"), data) != 0 { t.gt_fail_raw(str("cannot write fixture: ", relative), file, line); }
    return str(base, "/", relative);
}
fn gt_make_dir(t, root: u8[:], relative: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    t.gt_check_fixture_path(relative, "temp_dir", file, line);
    var current = str(root);
    for component in split(relative, '/') {
        let next = str(current, "/", component);
        current = copy(next);
        if !make_dir(current[..]) { t.gt_fail_raw(str("cannot create fixture directory: ", current), file, line); }
    }
    return current;
}
enum Base { Repo, Suite, Fixtures }
fn path(t, base: Base, relative: u8[:] = "", site: Site = Site { src_file(), src_line() }) -> u8[>..] {
    if find(relative, "\0") >= 0 { t.gt_fail_raw("NUL in path", site.file, site.line); }
    if starts_with(relative, "/") { return str(relative); }
    var root: u8[>..] = [];
    if !(base == Base.Fixtures && env("GOOSE_TEST_FIXTURES", root) && root.len > 0)
        && !(base != Base.Repo && env("GOOSE_TEST_SOURCE_DIR", root) && root.len > 0)
        && !(env("GOOSE_TEST_REPO", root) && root.len > 0)
        && !(env("PWD", root) && root.len > 0) {
        t.gt_fail_raw("cannot determine repository root: GOOSE_TEST_REPO and PWD are unset", site.file, site.line);
    }
    if relative.len > 0 { format(root, "/", relative); }
    return root;
}
fn read_fixture(t, relative: u8[:], site: Site = Site { src_file(), src_line() }) -> u8[>..] {
    let path = t.path(Base.Fixtures, relative, site);
    var data: u8[>..] = [];
    if !read_file(path, data) { t.gt_fail_raw(str("cannot read fixture: ", relative, " (", path, ")"), site.file, site.line); }
    return data;
}
