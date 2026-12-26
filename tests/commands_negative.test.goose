import testing from "../testing";
import process from "../process";
fn path(t: Test&) { t.fixture("../escape", "not allowed", Scratch.At { t.temp_dir() }); }
fn limit(t: Test&) { let _, _, _ = t.command(["yes"], ProcessOptions { limit: 1024 }); }
fn timeout(t: Test&) { let _, _, _ = t.command(["sleep", "1"], ProcessOptions { timeout_ms: 30 }); }
fn symlink(t: Test&) {
    let root = t.temp_dir("", Scratch.Fresh);
    let _, _, _ = t.command(["/bin/ln", "-s", "..", "parent"], ProcessOptions { cwd: root });
    t.fixture("parent/escape", "not allowed", Scratch.At { root });
}
fn extra(t: Test&) {
    t.in_sandbox() { dir => dir.fixture("extra", "data"); t.entries_equal(dir.root, []); };
}
