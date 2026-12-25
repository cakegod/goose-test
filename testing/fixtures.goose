// temp_dir() is per test or row. sandbox() is fresh.
fn temp_dir(t, relative: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    var root: u8[>..] = [];
    if !env("GOOSE_TEST_TMP", root) || root.len == 0 { t.gt_fail_raw("missing scratch directory: GOOSE_TEST_TMP is not set", file, line); }
    var name = str(root, "/case-", t.id);
    if t.iteration >= 0 { format(name, "-row-", t.iteration, "-seed-", t.seed); }
    if !make_dir(name) { t.gt_fail_raw(str("cannot create test directory: ", name), file, line); }
    if relative.len > 0 { return t.make_fixture_dir(name, relative, file, line); }
    return copy(name);
}
fn sandbox(t, file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    let path = str(t.temp_dir("", file, line), "/", t.sandbox_id);
    t.sandbox_id++;
    if is_dir(path) || !make_dir(path) { t.gt_fail_raw(str("cannot create fresh sandbox: ", path), file, line); }
    return path;
}
fn gt_check_fixture_path(t, relative: u8[:], label: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) {
    if find(relative, "\0") >= 0 { t.gt_fail_raw("NUL in fixture path", file, line); }
    for component in split(relative, '/') {
        if component.len == 0 || component == "." || component == ".." { t.gt_fail_raw(str("expected a relative fixture path: ", relative, " (", label, ")"), file, line); }
    }
}
fn write_fixture(t, root: u8[:], relative: u8[:], data: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    t.gt_check_fixture_path(relative, "write_fixture", file, line);
    if find(root, "\0") >= 0 || gt_fixture(str(root, "\0"), str(relative, "\0"), data) != 0 { t.gt_fail_raw(str("cannot write fixture: ", relative), file, line); }
    return str(root, "/", relative);
}
struct Sandbox { test: Test&, root: const u8[:] }
fn gt_root(t: Test&) -> const u8[:] { return ""; }
fn gt_root(dir: Sandbox&) -> const u8[:] { return dir.root; }
fn gt_test(t: Test&) -> Test& { return t; }
fn gt_test(dir: Sandbox&) -> Test& { return dir.test; }
fn fixture(owner, relative: u8[:], data: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    let t .= gt_test(owner);
    let root = gt_root(owner);
    if root.len > 0 { return t.write_fixture(root, relative, data, file, line); }
    return t.write_fixture(t.temp_dir("", file, line), relative, data, file, line);
}
fn make_fixture_dir(t, root: u8[:], relative: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    t.gt_check_fixture_path(relative, "make_fixture_dir", file, line);
    var current = str(root);
    for component in split(relative, '/') {
        let next = str(current, "/", component);
        current = copy(next);
        if !make_dir(current[..]) { t.gt_fail_raw(str("cannot create fixture directory: ", current), file, line); }
    }
    return current;
}
fn repo_root(t, file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    var root: u8[>..] = [];
    if env("GOOSE_TEST_REPO", root) && root.len > 0 { return root; }
    if env("PWD", root) && root.len > 0 { return root; }
    t.gt_fail_raw("cannot determine repository root: GOOSE_TEST_REPO and PWD are unset", file, line);
    return str(".");
}
fn suite_root(t, file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    var root: u8[>..] = [];
    if env("GOOSE_TEST_SOURCE_DIR", root) && root.len > 0 { return root; }
    return t.repo_root(file, line);
}
fn fixture_path(t, relative: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    if find(relative, "\0") >= 0 { t.gt_fail_raw("NUL in fixture path", file, line); }
    if starts_with(relative, "/") { return str(relative); }
    var base: u8[>..] = [];
    if env("GOOSE_TEST_FIXTURES", base) && base.len > 0 { return str(base, "/", relative); }
    return str(t.suite_root(file, line), "/", relative);
}
fn repo_path(t, relative: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    if find(relative, "\0") >= 0 { t.gt_fail_raw("NUL in repository path", file, line); }
    if starts_with(relative, "/") { return str(relative); }
    return str(t.repo_root(file, line), "/", relative);
}
fn read_fixture(t, relative: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    let path = t.fixture_path(relative, file, line);
    var data: u8[>..] = [];
    if !read_file(path, data) { t.gt_fail_raw(str("cannot read fixture: ", relative, " (", path, ")"), file, line); }
    return data;
}
fn copy_fixture(t, source: u8[:], root: u8[:], relative: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    let path = if starts_with(source, "/") { str(source) } else { t.fixture_path(source, file, line) };
    var data: u8[>..] = [];
    if !read_file(path, data) { t.gt_fail_raw(str("cannot read source fixture: ", source, " (", path, ")"), file, line); }
    return t.write_fixture(root, relative, data, file, line);
}
