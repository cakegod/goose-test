import testing from "../testing";
import process from "../process";
import std;
fn test_checks(t: Test&) {
    t.expect_assertions(10);
    t.not_equal("one", "two"); t.is_empty(""); t.is_not_empty("hello");
    t.starts_with("hello", "hel"); t.ends_with("hello", "lo");
    t.approx_equal(0.1 + 0.2, 0.3, 1e-8);
    t.bytes_equal("\xff", "\xff");
    t.json_equal("\"abc\"", "\"a\\u0062c\"");
    t.json_equal("{\"x\":[1,null],\"ok\":true}", "{\"ok\":true,\"x\":[1,null]}");
    t.is_true(true);
}
fn test_fixtures(t: Test&) {
    let dir = t.sandbox();
    let path = t.write_fixture(dir, "in/bytes", "before");
    t.is_present(path); t.is_absent(str(dir, "/missing"));
    t.reject(["/bin/sh", "-c", "echo 'bad input' >&2; exit 7"], "bad input", ProcessOptions { cwd: dir }, 7);
    t.file_bytes_equal(path, "before");
}
fn test_table(t: Test&) {
    t.expect_cases(3);
    t.each([2, 4, 6]) { x => t.equal(x % 2, 0); };
}
fn test_sandbox(t: Test&) {
    t.in_sandbox() { dir =>
        dir.fixture("file", "original");
        t.preserve(str(dir.root, "/file")) {
            let code, out, err = dir.run(["/bin/cat", "file"]);
            t.equal(code, 0); t.is_empty(err); t.equal(out, "original");
        };
    };
}
fn test_command_only(t: Test&) { let _, _ = t.expect(["/bin/true"], ProcessOptions {}); }
fn test_links(t: Test&) {
    t.in_sandbox() { dir =>
        dir.fixture("a", "old"); dir.hardlink("a", "b"); dir.symlink("a", "c");
        dir.fixture("a", "new");
        t.file_bytes_equal(str(dir.root, "/b"), "old"); t.file_bytes_equal(str(dir.root, "/c"), "new");
        t.entries_equal(dir.root, ["a", "b", "c"]);
    };
}
