import testing from "../testing";
import process from "../process";
import std;
fn test_checks(t: Test&) {
    t.count(Count.Assertions, 10);
    t.check("one" != "two"); t.equal("".len, 0); t.check("hello".len > 0);
    t.check(starts_with("hello", "hel")); t.check(ends_with("hello", "lo"));
    t.approx_equal(0.1 + 0.2, 0.3, 1e-8);
    t.bytes_equal("\xff", "\xff");
    t.json_equal("\"abc\"", "\"a\\u0062c\"");
    t.json_equal("{\"x\":[1,null],\"ok\":true}", "{\"ok\":true,\"x\":[1,null]}");
    t.check(true);
}
fn test_fixtures(t: Test&) {
    let dir = t.temp_dir("", Scratch.Fresh);
    let path = t.fixture("in/bytes", "before", Scratch.At { dir });
    t.equal(file_exists(path) || is_dir(path), true); let missing = str(dir, "/missing"); t.equal(file_exists(missing) || is_dir(missing), false);
    t.command(["/bin/sh", "-c", "echo 'bad input' >&2; exit 7"], ProcessOptions { cwd: dir }, Exit.Reject { "bad input", 7 });
    t.file_bytes_equal(path, "before");
}
fn test_table(t: Test&) {
    t.count(Count.Cases, 3);
    t.each([2, 4, 6]) { x => t.equal(x % 2, 0); };
}
fn test_named_tables(t: Test&) {
    t.each([2, 4, 6], "even-") { x => t.equal(x % 2, 0); };
    t.each(2, "index-") { i => t.check(i >= 0 && i <= 1); };
}
fn test_sandbox(t: Test&) {
    t.in_sandbox() { dir =>
        let input = dir.fixture("file", "original");
        t.preserve(input) {
            let code, out, err = dir.command(["/bin/cat", "file"], ProcessOptions {}, Exit.Raw);
            t.equal(code, 0); t.equal(err.len, 0); t.equal(out, "original");
        };
    };
}
fn test_command_only(t: Test&) { let _, _, _ = t.command(["/bin/true"], ProcessOptions {}); }
fn test_links(t: Test&) {
    t.in_sandbox() { dir =>
        dir.fixture("a", "old");
        let hard = dir.link("a", "b", Link.Hard);
        let soft = dir.link("a", "c", Link.Symbolic);
        dir.fixture("a", "new");
        t.file_bytes_equal(hard, "old"); t.file_bytes_equal(soft, "new");
        t.entries_equal(dir.root, ["a", "b", "c"]);
    };
}
