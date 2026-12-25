import testing;
import process;

fn test_once(t: Test&) {
    var calls = 0;
    fn next() -> i64 { calls++; return calls; }
    t.compare(next(), next()) { a, b => a < b };
    t.equal(calls, 2);
}

fn test_scope(t: Test&) {
    let a = t.fixture("x", "a", Scratch.Fresh);
    let b = t.fixture("x", "b", Scratch.Fresh);
    t.file_bytes_equal(a, "a");
    t.file_bytes_equal(b, "b");
    t.check(a != b);
}

fn test_compare_return(t: Test&) {
    t.check(true);
    t.compare(1, 2) { a, b => if a != b { return; } a == b };
}

fn test_invalid_key(t: Test&) { t.named("label", Key.Id { "" }) { t.check(true); }; }
fn test_invalid_root(t: Test&) { t.fixture("file", "x", Scratch.At { "" }); t.check(true); }
fn test_invalid_exit(t: Test&) { t.command(["/bin/true"], ProcessOptions {}, Exit.Reject { "bad", 0 }); }
fn test_raw(t: Test&) { let _, _, _ = t.command(["/bin/true"], ProcessOptions {}, Exit.Raw); }
fn test_invalid_count(t: Test&) { t.each(-1) { _ => t.check(true); }; }
