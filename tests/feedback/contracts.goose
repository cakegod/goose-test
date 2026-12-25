import testing;
import process;
import std;
fn test_wrapped(t: Test&) {
    t.named("one") {
        let path = t.fixture("f", "old");
        t.context("case", 1) {
            t.preserve(path) {
                t.fixture("f", "new", Scratch.At { t.temp_dir() });
                t.done_row();
            };
        };
    };
}
fn test_bare(t: Test&) {
    let path = t.fixture("f", "old");
    t.file_bytes_equal(path, "old");
    t.preserve(path) {
        t.fixture("f", "new", Scratch.At { t.temp_dir() });
        return;
    };
}
fn test_setup_only(t: Test&) {
    let path = t.fixture("f", "old");
    t.link(path, str(t.temp_dir(), "/g"), Link.Hard);
}
fn test_isolation(t: Test&) {
    t.each([1, 2]) { i =>
        let missing = str(t.temp_dir(), "/f"); t.equal(file_exists(missing) || is_dir(missing), false);
        t.file_bytes_equal(t.fixture("f", str(i)), str(i));
    };
}
fn test_duplicate_property(t: Test&) {
    t.generated(2) { i, _ => t.check(i >= 0 && i <= 1); };
    t.generated(2) { i, _ => t.check(i >= 0 && i <= 1); };
}
